package replication

import (
	"strings"
	"testing"
	"time"

	"github.com/eleutherius/btrepl/internal/btrfs"
)

func TestMaxAnchorAgeFrom(t *testing.T) {
	cases := []struct {
		in string
		d  time.Duration
		ok bool
	}{
		{"", 0, true},
		{"1h", time.Hour, true},
		{"168h", 7 * 24 * time.Hour, true},
		{"0s", 0, true},
		{"bogus", 0, false},
		{"-5s", 0, false},
	}
	for _, c := range cases {
		d, ok := MaxAnchorAgeFrom(c.in)
		if d != c.d || ok != c.ok {
			t.Errorf("MaxAnchorAgeFrom(%q) = %v, %v; want %v, %v", c.in, d, ok, c.d, c.ok)
		}
	}
}

func TestAnchorStatus(t *testing.T) {
	a, b, c := localSnap(0), localSnap(1), localSnap(2)
	local := []btrfs.Snapshot{a, b, c}
	localBySubvol := map[string][]btrfs.Snapshot{"@data": local}

	cur := cursors{}
	cur.set("s1", "@data", b)
	cur.set("s2", "@data", c)

	// now = t0 + 3h: b is 2h old, c is 1h old.
	now := t0.Add(3 * time.Hour)
	got := AnchorStatus(cur, localBySubvol, []string{"@data"}, []string{"s1", "s2"}, 0, now)
	if len(got) != 2 {
		t.Fatalf("got %d anchors, want 2: %+v", len(got), got)
	}
	if got[0].Slave != "s1" || got[0].Subvol != "@data" || got[0].Name != b.Name || got[0].Age != 2*time.Hour || got[0].Expired {
		t.Errorf("anchor 0 = %+v", got[0])
	}
	if got[1].Slave != "s2" || got[1].Name != c.Name || got[1].Age != time.Hour || got[1].Expired {
		t.Errorf("anchor 1 = %+v", got[1])
	}

	// A cursor whose snapshot is not in local (pruned) is skipped.
	cur.set("s3", "@data", c)
	localBySubvol["@data"] = []btrfs.Snapshot{a}
	if got := AnchorStatus(cur, localBySubvol, []string{"@data"}, []string{"s3"}, 0, now); len(got) != 0 {
		t.Fatalf("got %+v, want none", got)
	}

	// maxAge expiry: b (2h old) is marked expired with maxAge 1h, c (1h) is not.
	maxAge := time.Hour
	got = AnchorStatus(cur, map[string][]btrfs.Snapshot{"@data": local}, []string{"@data"}, []string{"s1", "s2"}, maxAge, now)
	if len(got) != 2 || !got[0].Expired || got[1].Expired {
		t.Fatalf("got %+v, want b expired and c not", got)
	}
}

func TestFormatAnchor(t *testing.T) {
	a := Anchor{Subvol: "@data", Name: "btrepl_data_20261104T110000", Age: 2 * time.Hour}
	got := FormatAnchor(a)
	for _, want := range []string{"  @data", a.Name, "   2h ago"} {
		if !strings.Contains(got, want) {
			t.Errorf("FormatAnchor = %q, want it to contain %q", got, want)
		}
	}
	if strings.Contains(got, "older than max_anchor_age") {
		t.Errorf("FormatAnchor = %q, want no expiry note", got)
	}
	expired := Anchor{Subvol: "@postgres", Name: "btrepl_postgres_20261101T100000", Age: 7 * 24 * time.Hour, Expired: true}
	got = FormatAnchor(expired)
	for _, want := range []string{"  @postgres", expired.Name, "   7d ago  (older than max_anchor_age, will be released)"} {
		if !strings.Contains(got, want) {
			t.Errorf("FormatAnchor = %q, want it to contain %q", got, want)
		}
	}
}

func TestAgeAgo(t *testing.T) {
	cases := map[time.Duration]string{
		30 * time.Minute:    "30m ago",
		2 * time.Hour:       "2h ago",
		23 * time.Hour:      "23h ago",
		7 * 24 * time.Hour:  "7d ago",
		26 * 24 * time.Hour: "26d ago",
	}
	for d, want := range cases {
		if got := ageAgo(d); got != want {
			t.Errorf("ageAgo(%v) = %q, want %q", d, got, want)
		}
	}
}
