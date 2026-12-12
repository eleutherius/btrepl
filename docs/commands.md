# Commands

All commands accept `-c /path/to/config.yaml` to override the default config path (`/etc/btrepl/config.yaml`).

## `init-master`

```text
btrepl init-master [--force]
```

Initialize config, snapshot dir, btrfs quota. Fails if `btrfs_root` is not the top level of a btrfs mount, unless `--force`.

## `serve`

```text
btrepl serve [--addr unix:<path>]
btrepl serve --addr <host>:<port> --tls-cert <file> --tls-key <file> --tls-client-ca <file>
```

Start gRPC daemon with internal replication loop. Listens on the root-only socket `/run/btrepl/btrepl.sock` by default; TCP requires mutual TLS, see [gRPC API](grpc.md).

## `add-slave`

```text
btrepl add-slave -s <host>[:port] [--no-restrict]
```

Add a slave, record its SSH host key if it is new, and restrict the master's key on it to `btrepl ssh-filter`.

## `del-slave`

```text
btrepl del-slave -s <IP>
```

Remove a slave.

## `run`

```text
btrepl run [--dry-run]
```

Run one replication cycle manually. Fails if another cycle is running on this host.

With `--dry-run` it connects to the slaves and prints what the cycle would send (incremental from which parent, or full) and prune on each side, using the newest existing snapshot. It changes nothing: no snapshot, no send, no delete and no cursor update.

## `status`

```text
btrepl status [-s <IP>]
```

Show timer state, snapshot counts, optionally remote latest snapshot.

## `standalone`

```text
btrepl standalone
```

Promote latest snapshot to writable, detach from replication. See [Failover](failover.md).

## `clear`

```text
btrepl clear
```

Stop replication and delete all local snapshots.

## `ssh-filter`

```text
btrepl ssh-filter
```

Forced command for the master's key on a slave, see [SSH access](ssh.md#restricting-the-masters-key).
