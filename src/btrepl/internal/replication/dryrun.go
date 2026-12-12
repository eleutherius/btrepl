package replication

import (
	"fmt"
	"io"
	"strings"
	"time"

	"github.com/eleutherius/btrepl/internal/btrfs"
)

// DryRun connects to every slave and prints what the next cycle would send
// and prune. It changes nothing: it takes no snapshot (it plans with the
// newest existing one), sends nothing, deletes nothing and does not save the
// cursors.
func (r *Replicator) DryRun(w io.Writer) error {
	if len(r.cfg.Slaves) == 0 {
		fmt.Fprintln(w, "no slaves configured, nothing to replicate")
		return nil
	}

	infos, err := r.btrfs.ListSubvolumes()
	if err != nil {
		return fmt.Errorf("list local subvolumes: %w", err)
	}
	local := make(map[string][]btrfs.Snapshot, len(r.cfg.Subvolumes))
	for _, subvol := range r.cfg.Subvolumes {
		local[subvol] = r.btrfs.Snapshots(subvol, infos)
	}

	cur, err := loadCursors(CursorPath(r.btrfs.SnapshotDirPath()))
	if err != nil {
		r.log.Warn("read replication cursors, planning without them", "err", err)
		cur = cursors{}
	}

	var lastErr error
	for _, slave := range r.cfg.Slaves {
		if err := r.dryRunSlave(w, slave, local, cur); err != nil {
			r.log.Error("dry run failed", "slave", slave, "err", err)
			lastErr = err
		}
	}

	for _, subvol := range r.cfg.Subvolumes {
		dryRunLocalPrune(w, subvol, local[subvol], r.cfg.Slaves, r.cfg.KeepSender, cur, r.maxAnchorAge(), time.Now())
	}
	return lastErr
}

func (r *Replicator) dryRunSlave(w io.Writer, slave string, local map[string][]btrfs.Snapshot, cur cursors) error {
	ssh, err := Dial(r.cfg, slave, false)
	if err != nil {
		return fmt.Errorf("connect %s: %w", slave, err)
	}
	defer ssh.Close()

	infos, err := listRemoteSubvolumes(ssh, r.cmds)
	if err != nil {
		return err
	}

	var lastErr error
	for _, subvol := range r.cfg.Subvolumes {
		remote := r.btrfs.Snapshots(subvol, infos)
		p, err := planSubvol(local[subvol], remote, r.cfg.KeepReceiver, cur, slave, subvol)
		if err != nil {
			r.log.Error("subvol dry run failed", "subvol", subvol, "slave", slave, "err", err)
			lastErr = err
		}
		printSubvolPlan(w, slave, subvol, p)
	}
	return lastErr
}

// subvolPlan is what one cycle would do for a subvolume on one slave.
type subvolPlan struct {
	Latest      *btrfs.Snapshot
	Parent      *btrfs.Snapshot
	Send        bool
	Garbage     []btrfs.Snapshot
	RemotePrune []btrfs.Snapshot
}

// planSubvol mirrors replicateSubvol's decisions using the same pure
// functions, and applies the same cursor changes in memory (they are never
// saved by a dry run).
func planSubvol(local, remote []btrfs.Snapshot, keep int, cur cursors, slave, subvol string) (subvolPlan, error) {
	complete, garbage := splitRemote(remote, local)
	p := subvolPlan{Garbage: garbage}

	latest := newestReadOnly(local)
	if latest == nil {
		return p, fmt.Errorf("no local snapshot of %s to send", subvol)
	}
	p.Latest = latest

	parent := latestCommon(local, complete)
	if parent == nil {
		cur.clear(slave, subvol)
	} else {
		cur.set(slave, subvol, *parent)
	}
	p.Parent = parent

	if parent == nil || parent.Name != latest.Name {
		p.Send = true
		cur.set(slave, subvol, *latest)
		// A real cycle receives this snapshot under the same name, where it
		// is the newest, so planRemotePrune keeps it.
		complete = append(complete, *latest)
	}
	p.RemotePrune = planRemotePrune(complete, keep)
	return p, nil
}

func printSubvolPlan(w io.Writer, slave, subvol string, p subvolPlan) {
	for _, g := range p.Garbage {
		fmt.Fprintf(w, "slave %s  %s  prune remote: %s (incomplete receive)\n", slave, subvol, g.Name)
	}
	if p.Latest == nil {
		fmt.Fprintf(w, "slave %s  %s  no local snapshot to send (a run would create one)\n", slave, subvol)
		return
	}
	if p.Send {
		fmt.Fprintf(w, "slave %s  %s  send %s  parent %s\n", slave, subvol, p.Latest.Name, snapName(p.Parent))
	} else {
		fmt.Fprintf(w, "slave %s  %s  up to date %s\n", slave, subvol, p.Latest.Name)
	}
	for _, s := range p.RemotePrune {
		fmt.Fprintf(w, "slave %s  %s  prune remote: %s\n", slave, subvol, s.Name)
	}
}

// dryRunLocalPrune prints the local prune plan, including the snapshots that
// would be kept past keep_sender as anchors of slaves.
func dryRunLocalPrune(w io.Writer, subvol string, local []btrfs.Snapshot, slaves []string, keep int, cur cursors, maxAge time.Duration, now time.Time) {
	plan := planLocalPrune(local, keep, subvol, slaves, cur, maxAge, now)
	for _, s := range plan.Delete {
		if expired := plan.Expired[s.Name]; expired != nil {
			fmt.Fprintf(w, "local  %s  prune: %s (expired: anchor of %s)\n", subvol, s.Name, strings.Join(expired, ", "))
		} else {
			fmt.Fprintf(w, "local  %s  prune: %s\n", subvol, s.Name)
		}
	}
	for _, s := range local {
		if held := plan.Held[s.Name]; held != nil {
			fmt.Fprintf(w, "local  %s  keep: %s (held: anchor of %s)\n", subvol, s.Name, strings.Join(held, ", "))
		}
	}
}
