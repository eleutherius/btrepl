package replication

import (
	"strings"
	"testing"
	"time"

	"github.com/eleutherius/btrepl/internal/btrfs"
)

func TestPlanSubvolSendsNewestIncremental(t *testing.T) {
	a, b, c := localSnap(0), localSnap(1), localSnap(2)
	cur := cursors{}
	p, err := planSubvol([]btrfs.Snapshot{a, b, c}, []btrfs.Snapshot{received(a), received(b)}, 2, cur, "10.0.0.2", "@data")
	if err != nil {
		t.Fatal(err)
	}
	if !p.Send || p.Latest.Name != c.Name {
		t.Fatalf("send = %v, latest = %v, want send %s", p.Send, p.Latest, c.Name)
	}
	if p.Parent == nil || p.Parent.Name != b.Name {
		t.Fatalf("parent = %v, want %s", p.Parent, b.Name)
	}
	if len(p.RemotePrune) != 1 || p.RemotePrune[0].Name != a.Name {
		t.Errorf("prune = %v, want %s", names(p.RemotePrune), a.Name)
	}
	if got, ok := cur.get("10.0.0.2", "@data"); !ok || got.UUID != c.SendUUID() {
		t.Errorf("cursor = %v, want %s", got, c.Name)
	}
}

func TestPlanSubvolPrunesRemoteBeyondKeep(t *testing.T) {
	a, b, c := localSnap(0), localSnap(1), localSnap(2)
	var remote []btrfs.Snapshot
	for h := 0; h < 2; h++ {
		remote = append(remote, received(localSnap(h)))
	}
	p, err := planSubvol([]btrfs.Snapshot{a, b, c}, remote, 2, cursors{}, "10.0.0.2", "@data")
	if err != nil {
		t.Fatal(err)
	}
	// The send adds c, so three complete snapshots with keep 2 delete a.
	if got, want := names(p.RemotePrune), []string{a.Name}; !equal(got, want) {
		t.Errorf("prune = %v, want %v", got, want)
	}
}

func TestPlanSubvolUpToDate(t *testing.T) {
	a, b := localSnap(0), localSnap(1)
	cur := cursors{}
	p, err := planSubvol([]btrfs.Snapshot{a, b}, []btrfs.Snapshot{received(a), received(b)}, 1, cur, "10.0.0.2", "@data")
	if err != nil {
		t.Fatal(err)
	}
	if p.Send {
		t.Errorf("send = true, want up to date")
	}
	if p.Parent == nil || p.Parent.Name != b.Name {
		t.Errorf("parent = %v, want %s", p.Parent, b.Name)
	}
}

func TestPlanSubvolFullSendWithoutCommonParent(t *testing.T) {
	a := localSnap(0)
	other := received(localSnap(5))
	other.ReceivedUUID = "some-other-master"
	cur := cursors{}
	cur.set("10.0.0.2", "@data", a)
	p, err := planSubvol([]btrfs.Snapshot{a}, []btrfs.Snapshot{other}, 1, cur, "10.0.0.2", "@data")
	if err != nil {
		t.Fatal(err)
	}
	if !p.Send || p.Parent != nil {
		t.Fatalf("send = %v, parent = %v, want full send", p.Send, p.Parent)
	}
	if got, ok := cur.get("10.0.0.2", "@data"); !ok || got.UUID != a.SendUUID() {
		t.Errorf("cursor = %v, want %s", got, a.Name)
	}
}

func TestPlanSubvolReportsGarbage(t *testing.T) {
	a, b := localSnap(0), localSnap(1)
	p, err := planSubvol([]btrfs.Snapshot{a, b}, []btrfs.Snapshot{received(a), partial(b)}, 1, cursors{}, "10.0.0.2", "@data")
	if err != nil {
		t.Fatal(err)
	}
	if got, want := names(p.Garbage), []string{b.Name}; !equal(got, want) {
		t.Errorf("garbage = %v, want %v", got, want)
	}
	if p.Parent == nil || p.Parent.Name != a.Name {
		t.Errorf("parent = %v, want %s", p.Parent, a.Name)
	}
}

func TestDryRunLocalPrunePrintsHeldAnchor(t *testing.T) {
	var local []btrfs.Snapshot
	for h := 0; h < 6; h++ {
		local = append(local, localSnap(h))
	}
	cur := cursors{}
	cur.set("10.0.0.3", "@data", local[1])

	var out strings.Builder
	dryRunLocalPrune(&out, "@data", local, []string{"10.0.0.3"}, 2, cur, 0, t0.Add(6*time.Hour))

	got := out.String()
	for _, i := range []int{0, 2, 3} {
		if !strings.Contains(got, "prune: "+local[i].Name) {
			t.Errorf("missing prune of %s:\n%s", local[i].Name, got)
		}
	}
	for _, i := range []int{1, 4, 5} {
		if strings.Contains(got, "prune: "+local[i].Name) {
			t.Errorf("unexpected prune of %s:\n%s", local[i].Name, got)
		}
	}
	if !strings.Contains(got, "keep: "+local[1].Name+" (held: anchor of 10.0.0.3)") {
		t.Errorf("missing held anchor:\n%s", got)
	}
}

func equal(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}
