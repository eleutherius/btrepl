<div class="bt-hero" markdown>

# Keep standby btrfs nodes in sync

btrepl snapshots your subvolumes on a master node, streams each new snapshot to one or more slaves as an incremental btrfs send over SSH, and turns a slave into a writable node with one command when the master is gone.

```bash
curl -LsSf https://eleutherius.github.io/btrepl/install.sh | sh
```

<p class="bt-install-note">Debian, Ubuntu, Fedora, RHEL, openSUSE, Arch and Alpine on amd64 and arm64. APT and RPM repositories, packages and source builds are in <a href="installation/">Installation</a>.</p>

</div>

<figure class="bt-chart">
<div class="bt-chart__scroll">
<svg viewBox="0 0 640 250" role="img" aria-labelledby="bt-chart-cycle-title bt-chart-cycle-desc">
<title id="bt-chart-cycle-title">Replication drawn as a timetable</title>
<desc id="bt-chart-cycle-desc">The master takes a snapshot every hour from 10:00 to 13:00. Slave A receives each one shortly after it is taken; the 13:00 snapshot is sent incrementally from 12:00. Slave B receives 10:00, is offline until about 12:30, and then receives 13:00 incrementally from 10:00.</desc>
<g class="grid">
<line x1="150" y1="38" x2="150" y2="228"/>
<line x1="270" y1="38" x2="270" y2="228"/>
<line x1="390" y1="38" x2="390" y2="228"/>
<line x1="510" y1="38" x2="510" y2="228"/>
</g>
<text class="time" x="0" y="26">UTC</text>
<text class="time" x="150" y="26" text-anchor="middle">10:00</text>
<text class="time" x="270" y="26" text-anchor="middle">11:00</text>
<text class="time" x="390" y="26" text-anchor="middle">12:00</text>
<text class="time" x="510" y="26" text-anchor="middle">13:00</text>
<text class="station" x="0" y="72">master</text>
<text class="station" x="0" y="152">slave A</text>
<text class="station" x="0" y="222">slave B</text>
<path class="track" d="M84 66H632"/>
<path class="track" d="M84 146H632"/>
<path class="track" d="M84 216H236"/>
<path class="track track--off" d="M244 216H444"/>
<path class="track" d="M452 216H632"/>
<path class="gap" d="M176 146H188"/>
<path class="gap" d="M542 146H555"/>
<path class="send" d="M150 66L168 146"/>
<path class="send" d="M150 66L210 216"/>
<path class="send" d="M270 66L288 146"/>
<path class="send" d="M390 66L408 146"/>
<path class="send send--now" d="M510 66L528 146"/>
<path class="send send--now" d="M510 66L582 216"/>
<circle class="parent" cx="150" cy="66" r="10.5"/>
<circle class="parent" cx="210" cy="216" r="10.5"/>
<circle class="parent" cx="390" cy="66" r="10.5"/>
<circle class="parent" cx="408" cy="146" r="10.5"/>
<circle class="snap" cx="150" cy="66" r="5.5"/>
<circle class="snap" cx="270" cy="66" r="5.5"/>
<circle class="snap" cx="390" cy="66" r="5.5"/>
<circle class="snap" cx="510" cy="66" r="5.5"/>
<circle class="snap" cx="168" cy="146" r="5.5"/>
<circle class="snap" cx="288" cy="146" r="5.5"/>
<circle class="snap" cx="408" cy="146" r="5.5"/>
<circle class="snap snap--arriving" cx="528" cy="146" r="5.5"/>
<circle class="snap" cx="210" cy="216" r="5.5"/>
<circle class="snap snap--arriving" cx="582" cy="216" r="5.5"/>
<text class="note note--wide" x="505" y="110" text-anchor="end">parent 12:00</text>
<text class="note note--wide" x="565" y="196" text-anchor="end">parent 10:00</text>
<text class="note note--quiet" x="344" y="240" text-anchor="middle">offline</text>
</svg>
</div>
<figcaption>An example with an hourly interval. Each slanted line is one <code>btrfs send</code> from the master to a slave, and a hollow stop is a snapshot still arriving. Rings mark the parent of a send: the newest snapshot both sides have, matched by UUID. Slave A gets 13:00 as a small delta on top of 12:00. Slave B was offline for two hours, so the master kept 10:00 as its anchor and catches B up with a single incremental send.</figcaption>
</figure>

<div class="bt-routes" markdown>

## Start here

- [Installation](installation.md): the install script, signed APT and RPM repositories, `.deb` and `.rpm` files, or a build from source.
- [Getting started](getting-started.md): initialize the master, add the first slave and run a cycle.
- [Reference](configuration.md): every [config key](configuration.md), [CLI command](commands.md) and [RPC](grpc.md).
- [Comparison](comparison.md): how btrepl differs from btrbk and snapper, and when to use them together.

</div>

## What it does

`btrepl` runs on a **master** node and periodically pushes read-only btrfs snapshots to one or more **slave** nodes. Each replication cycle:

1. Takes one read-only snapshot of every configured subvolume, whether or not the slaves are reachable.
2. For each slave, finds the newest snapshot both sides have (the *parent*). Snapshots are matched by UUID, the way `btrfs receive` resolves the parent, so a snapshot on the slave counts only if its receive completed.
3. Streams `btrfs send -p <parent> <snap>` directly into `btrfs receive` on the slave over SSH — no temporary files, no intermediate buffer.
4. Prunes old snapshots on both sides (configurable retention). The master keeps the last snapshot it has in common with each slave, so a slave that was offline catches up with an incremental send.

When a slave needs to take over, `btrepl standalone` promotes the latest complete received snapshot to a writable subvolume, stopping replication cleanly. See [Failover](failover.md).

## How incremental send works

Snapshots are named `<snapshot_prefix><subvolume>_<UTC time>` and kept in `<btrfs_root>/<snapshot_dir>` on every node. In the chart above, the 13:00 send to slave A amounts to:

```bash
btrfs send -p /btrfs/.snapshots/btrepl_data_20240601T120000 \
              /btrfs/.snapshots/btrepl_data_20240601T130000 \
  | ssh slave-a btrfs receive /btrfs/.snapshots
```

`btrepl` runs this through its own SSH client, with the master's key restricted on the slave to the commands replication needs (see [SSH access](ssh.md)).

If no common snapshot exists, a full send is performed automatically. An interrupted receive leaves a writable snapshot without a received UUID on the slave; the next cycle deletes it before sending.

## Run modes

`btrepl` can run in two ways, sharing the same replication engine:

- **Daemon mode** — `btrepl serve` runs a gRPC server (on a root-only Unix socket, or TCP with mutual TLS) and an internal replication loop on the `interval` from the config. This is what the packages and the install script set up by default. See [gRPC API](grpc.md).
- **Timer mode** — a `btrepl.timer` systemd unit runs `btrepl run` once per tick. See [Systemd setup](systemd.md).

## License

MIT
