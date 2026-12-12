# ADR-0001: Pull mode

**Status:** Proposed
**Date:** 2026-12-12
**Deciders:** Oleksandr Liakhov

## Context

btrepl only pushes. The master dials every slave over SSH, lists its
subvolumes, runs `btrfs receive` there, and deletes snapshots there to
enforce `keep_receiver` and to clean up interrupted receives. The slave's
`authorized_keys` limits the master's key to `btrepl ssh-filter`, which
allows exactly the commands in `remote.Commands`, but that list includes
`btrfs subvolume delete` in the snapshot directory.

Three situations need the opposite direction, where the receiving node
connects to the sending one:

1. **Backups that a compromised master cannot destroy.** Today whoever owns
   the master can delete every snapshot on every slave through the allowed
   delete command. A backup that the protected host can reach and modify is
   not a backup against ransomware or an attacker with root.
2. **Receivers behind NAT.** A home server or an off-site box can reach the
   master, but the master cannot reach it.
3. **One backup server, many hosts.** The backup server schedules and holds
   the credentials; the hosts only expose a read-only source.

The engine already has the pieces that do not depend on direction: parent
choice by UUID (`latestCommon`, comparing `SendUUID` with `received_uuid`),
detection of interrupted receives (`splitRemote`), retention plans, the
idle timeout on a stalled stream, the run lock, and `standalone`. What is
tied to direction is who opens the connection, which side runs which btrfs
command, and how the sender learns which snapshot each receiver still needs
as its incremental parent (the anchor).

Terms used below: the **source** is the node whose subvolumes are
replicated (today's master); the **puller** is a receiving node that
connects to the source (a slave in pull mode).

## Decision

Add pull mode as a second, independent way to replicate. Push stays as it
is and a node can do both: push to some slaves and serve as a source to
pullers.

1. **The puller initiates.** Its config gets `sources:` (host, port,
   subvolumes); `btrepl pull` runs one cycle and `btrepl serve` runs pull
   cycles on the interval, under the same run lock. For each source and
   subvolume the puller lists the source's snapshots, picks the parent with
   the existing `latestCommon`, runs `btrfs send [-p parent] snap` on the
   source over SSH, and pipes the stream into a local `btrfs receive`.
   Leftovers of interrupted receives and retention (`keep_receiver`) are
   handled locally with the existing plans.
2. **The source exposes a read-only command set.** `remote.Commands` gets
   a source profile: mount info, the two subvolume listings, and
   `btrfs send` with an optional `-p`, where both paths must be snapshots
   in the snapshot directory with valid names, as `Allow` already checks
   for delete. The source profile has no delete, mkdir, chmod or receive.
3. **Each puller is registered on the source under a name bound to its
   key.** `btrepl add-peer NAME --key FILE` adds the key to the source's
   `authorized_keys` as
   `restrict,from=…,command="btrepl ssh-filter --peer NAME"` and adds
   `NAME` to `peers:` in the source config. The name comes from the key
   line, never from the puller, so one puller cannot speak for another.
   `del-peer` removes both. Registration is needed anyway, because the
   source must trust the puller's key.
4. **The source learns anchors from the send requests themselves.** When
   `ssh-filter --peer NAME` allows a send, it records for that peer and
   subvolume the requested parent and the snapshot being sent, in a new
   `peers` section of `.btrepl-cursors.json` (written under a file lock,
   since pulls can overlap). Local prune holds both. The next request
   confirms which one arrived: if the puller asks for the newer one as
   parent, the older is released; if it asks for the older one again, the
   send failed and the newer is released. No write command is added to the
   source profile.
5. **The source keeps snapshotting with no slaves.** The snapshot phase runs
   when `slaves` or `peers` is not empty, so a source that only serves
   pullers still takes a snapshot every interval. `max_anchor_age` applies
   to peer anchors as it does to slave anchors.

## Options considered for anchors

The anchor question decides the design: btrfs has no bookmarks, so an
incremental send needs the parent snapshot to exist on both sides. If the
source prunes it while a puller is away, the next pull is a full send.

### Option A: implicit, from send requests (chosen)

| Dimension | Assessment |
|---|---|
| Complexity | Medium: cursor logic in `ssh-filter`, file locking |
| Attack surface on the source | None added: send and list only |
| Correctness | Holds two snapshots per peer until the next pull confirms one |
| Operations | Nothing for the puller to do beyond pulling |

**Pros:** no state-changing command on the source; the anchor is exactly
the snapshot the puller asked for, so it cannot drift from reality;
survives a puller that dies mid-receive (the older snapshot is still held).
**Cons:** `ssh-filter` becomes stateful; between two pulls the source holds
one extra snapshot per peer and subvolume.

### Option B: explicit report after a successful receive

The puller runs an allowed `btrepl peer-hold SUBVOL UUID` on the source
after each receive.

| Dimension | Assessment |
|---|---|
| Complexity | Medium: a new command and its validation |
| Attack surface on the source | A state-changing command that a puller can call |
| Correctness | Exact, if the report is sent; a lost report means a stale anchor |
| Operations | Same as A |

**Pros:** the source holds only one snapshot per peer. **Cons:** a write
path on the source, which is what pull mode is meant to avoid; a puller
that crashes between receive and report leaves the old anchor until the
next pull; two round trips per subvolume.

### Option C: no anchors on the source

The source prunes by `keep_sender` alone, and a puller that falls behind
gets a full send.

| Dimension | Assessment |
|---|---|
| Complexity | Low |
| Attack surface on the source | None added |
| Correctness | Full sends after any absence longer than `keep_sender` intervals |
| Operations | Operators must size `keep_sender` to the longest outage |

**Pros:** simplest, stateless. **Cons:** gives up the property the push mode
just gained (an offline receiver catches up incrementally), and a full send
of a large subvolume over a slow link can take longer than the interval.

### Option D: the puller holds the source's snapshots alive by pulling often

Rejected: it depends on timing instead of state and fails exactly when it
matters, after an outage.

## Trade-off analysis

A and B differ in where the trust boundary sits. Pull mode exists so that
the receiving side can be trusted less by the source and the source can
reach nothing on the receiver; adding a write command to the source (B)
weakens the first half of that for a saving of one held snapshot. C keeps
the source simplest but brings back full sends after outages, which push
mode tests now guard against (`TestOfflineSlaveAnchor`). A costs one extra
held snapshot per peer and some state in `ssh-filter`, which is cheap on
btrfs since snapshots share extents.

Binding the peer name to the key line (decision 3) is what makes A safe: a
compromised puller can only move its own anchors, and the worst it can do is
make the source hold old snapshots, which `max_anchor_age` bounds.

## Consequences

- **Easier:** backups that survive a compromised source; receivers behind
  NAT; one backup server for many hosts; `standalone` works on a puller as
  on a slave.
- **Security properties:** the source cannot reach the puller at all. A
  compromised puller can read every snapshot in the source's snapshot
  directory (it is a backup of that data) and can delay pruning on the
  source up to `max_anchor_age`; it cannot delete, write or run anything
  else there.
- **Harder:** `ssh-filter` gains state and a lock; there are two
  replication directions to document, test and support; `status` must show
  peers and their anchors on the source and sources on the puller.
- **Freshness:** data on a puller is up to one source interval plus one
  puller interval old, against one interval in push mode.
- **Revisit:** whether `sources:` and `slaves:` should merge into a single
  `jobs:` list with a direction, as zrepl does, once both modes exist.

## Action items

1. [ ] Fix the stalled-send bug first (after `send_idle_timeout`, the next
   subvolume opens a session on the dead connection): pull mode reuses the
   same streaming code.
2. [ ] `remote.Commands`: source profile with `Send(snap, parent)` and its
   `Allow` checks; unit tests for paths outside the snapshot directory,
   bad names and injected options.
3. [ ] `ssh-filter --peer NAME`: select the source profile, record anchors
   under a file lock; `peers` section in the cursor file; unit tests for the
   confirm and release rules.
4. [ ] Source side: `peers:` config, snapshot phase when `slaves` or
   `peers` is set, `planLocalPrune` holds peer anchors, `add-peer` and
   `del-peer`.
5. [ ] Puller side: `sources:` config, `sshclient.PipeTo` (remote send into
   local receive, with the idle timeout), `btrepl pull`, the daemon loop,
   local cleanup and retention.
6. [ ] `status` and the gRPC `Status` show peers and sources.
7. [ ] Integration tests: the integrity and failure suites in pull
   direction, plus security tests (a puller cannot delete, receive or send
   outside the snapshot directory on the source; a peer cannot move another
   peer's anchor).
8. [ ] Docs: a pull mode page, configuration keys, the comparison table.
