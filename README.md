# btrepl

Automatic btrfs geo-replication with incremental send/receive over SSH.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/replication-dark.svg">
    <img alt="btrepl sends snapshots from a master to three slaves, first in full and then only the changes. When the master is lost, btrepl standalone promotes a slave, which serves the same data." src="docs/assets/replication-light.svg" width="880">
  </picture>
</p>

📖 **Documentation: <https://eleutherius.github.io/btrepl/>**

## What it does

`btrepl` runs on a **master** node and periodically pushes read-only btrfs snapshots to one or more **slave** nodes. Each replication cycle:

1. Takes one read-only snapshot of every configured subvolume, whether or not the slaves are reachable.
2. For each slave, finds the newest snapshot both sides have (the *parent*). Snapshots are matched by UUID, the way `btrfs receive` resolves the parent, so a snapshot on the slave counts only if its receive completed.
3. Streams `btrfs send -p <parent> <snap>` directly into `btrfs receive` on the slave over SSH — no temporary files, no intermediate buffer.
4. Prunes old snapshots on both sides (configurable retention). The master keeps the last snapshot it has in common with each slave, so a slave that was offline catches up with an incremental send.

When a slave needs to take over, `btrepl standalone` promotes the latest complete received snapshot to a writable subvolume, stopping replication cleanly.

It runs either as a **daemon** (`btrepl serve`, with a gRPC API for triggering runs, managing slaves and streaming logs) or from a **systemd timer**. Read more in the [Introduction](https://eleutherius.github.io/btrepl/).

## Install

```bash
curl -LsSf https://eleutherius.github.io/btrepl/install.sh | sh
```

The script supports Debian/Ubuntu, Fedora/RHEL, openSUSE, Arch and Alpine on `amd64` and `arm64`. There are also signed [APT](https://eleutherius.github.io/btrepl/installation/#apt-repository-debian-ubuntu) and [RPM](https://eleutherius.github.io/btrepl/installation/#rpm-repository-fedora-rhel-opensuse) repositories; `.deb` and `.rpm` files are also attached to every [release](https://github.com/eleutherius/btrepl/releases). See [Installation](https://eleutherius.github.io/btrepl/installation/) for options, packages and building from source.

## Quick start

```bash
btrepl init-master                  # create /etc/btrepl/config.yaml
vim /etc/btrepl/config.yaml         # set btrfs_root and subvolumes
btrepl add-slave -s 192.168.1.10    # register a slave and start replicating
btrepl status -s 192.168.1.10       # check snapshots on both sides
```

The master needs key-based root SSH access to each slave, and `btrfs-progs` on both sides. The full walkthrough is in [Getting started](https://eleutherius.github.io/btrepl/getting-started/).

## Documentation

| Page | What's inside |
|---|---|
| [Introduction](./docs/index.md) | How replication and incremental send work, run modes |
| [Installation](./docs/installation.md) | Requirements, install script, packages, build from source |
| [Getting started](./docs/getting-started.md) | Set up a master and the first slave |
| [Configuration](./docs/configuration.md) | All `config.yaml` keys |
| [Commands](./docs/commands.md) | CLI reference |
| [Systemd setup](./docs/systemd.md) | Daemon mode and timer mode |
| [gRPC API](./docs/grpc.md) | Proto and a Python client example |
| [Failover](./docs/failover.md) | Promote a slave to a standalone node |
| [Comparison](./docs/comparison.md) | btrepl vs btrbk and snapper |

## Repository layout

- [`src/btrepl/`](src/btrepl/) — Go module: CLI, gRPC daemon, [proto](src/btrepl/api/btrepl.proto)
- [`src/pybtrepl/`](src/pybtrepl/) — Python gRPC client
- [`tests/integration/`](tests/integration/) — pytest integration tests against an Incus cluster (VMs or containers)
- [`docs/`](docs/) — MkDocs sources of the documentation site

Build with `make build` (binaries), `make deb` / `make rpm` / `make archives`, or `make packages` (all three).

## License

MIT
