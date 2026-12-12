package replication

import (
	"fmt"
	"time"

	"github.com/eleutherius/btrepl/internal/btrfs"
)

// Anchor is the anchor snapshot of one slave and subvolume: the newest
// local snapshot that the slave also has. A slave that was offline catches
// up with an incremental send from this snapshot, and status shows it
// with its age.
type Anchor struct {
	Slave  string
	Subvol string
	Name   string
	Age    time.Duration
	// Expired reports that the anchor is older than max_anchor_age,
	// so pruning will release it and the next send to the slave is full.
	Expired bool
}

// AnchorStatus returns the anchors for each slave and subvolume, in
// slave then subvol order. local maps subvol -> master-side snapshots;
// a cursor whose snapshot is not in local (it was pruned) is skipped.
func AnchorStatus(cur cursors, local map[string][]btrfs.Snapshot, subvols, slaves []string, maxAge time.Duration, now time.Time) []Anchor {
	var out []Anchor
	for _, slave := range slaves {
		for _, subvol := range subvols {
			c, ok := cur.get(slave, subvol)
			if !ok {
				continue
			}
			s := c.find(local[subvol])
			if s == nil {
				continue
			}
			a := Anchor{Slave: slave, Subvol: subvol, Name: s.Name, Age: now.Sub(s.Time)}
			if maxAge > 0 && a.Age > maxAge {
				a.Expired = true
			}
			out = append(out, a)
		}
	}
	return out
}

// FormatAnchor renders one anchor as a status line:
// "  @data                  btrepl_data_...   2h ago", plus
// "  (older than max_anchor_age, will be released)" when expired.
func FormatAnchor(a Anchor) string {
	line := fmt.Sprintf("  %-20s  %s   %s", a.Subvol, a.Name, ageAgo(a.Age))
	if a.Expired {
		line += "  (older than max_anchor_age, will be released)"
	}
	return line
}

// ageAgo renders d as a relative age: "2h ago", "7d ago".
func ageAgo(d time.Duration) string {
	if d < 0 {
		d = 0
	}
	switch {
	case d < time.Hour:
		return fmt.Sprintf("%dm ago", int(d/time.Minute))
	case d < 24*time.Hour:
		return fmt.Sprintf("%dh ago", int(d/time.Hour))
	default:
		return fmt.Sprintf("%dd ago", int(d/(24*time.Hour)))
	}
}
