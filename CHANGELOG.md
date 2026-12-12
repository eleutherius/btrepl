# Changelog

## [Unreleased]

### Added

- Releases carry `btrepl_linux_<arch>.tar.gz` archives with the binary, `btrepl.service`, the license and the README.
- A LICENSE file (MIT).

### Changed

- `install.sh` installs the `btrepl` package from the APT or RPM repository on Debian/Ubuntu, Fedora/RHEL and openSUSE with systemd, so btrepl updates with the system. Elsewhere, or with `BTREPL_VERSION`, `BTREPL_INSTALL_DIR` or `BTREPL_NO_SERVICE`, it installs the release archive. `BTREPL_METHOD=repo|archive` chooses explicitly. The repository signing key is embedded in the script.
- Releases no longer carry the bare binaries and `btrepl.service`; they are in the archives. `install.sh` still installs older releases that have no archives.
- `install.sh` is no longer attached to releases. Use `https://eleutherius.github.io/btrepl/install.sh`, which serves it as of the latest release tag and carries a provenance attestation. Links to `releases/latest/download/install.sh` stop working with the next release.

## [0.3.0] - 2026-12-12

### Added

- `btrepl --version`. Builds already set the version, but no command printed it.
- The latest `install.sh` is served from the site: `curl -LsSf https://eleutherius.github.io/btrepl/install.sh | sh`. The release URL keeps working.
- A signed APT repository at `https://eleutherius.github.io/btrepl/apt` with the `.deb` packages of all releases. See [Installation](https://eleutherius.github.io/btrepl/installation/#apt-repository-debian-ubuntu).
- A signed RPM repository for dnf, yum and zypper at `https://eleutherius.github.io/btrepl/rpm`. See [Installation](https://eleutherius.github.io/btrepl/installation/#rpm-repository-fedora-rhel-opensuse).

### Changed

- The `.deb` package depends on `btrfs-progs` and `openssh-client`; the `.rpm` on `openssh-clients`.

### Development

- Integration tests run on Incus (VMs, or privileged containers where there is no KVM) instead of OrbStack, locally, on a remote Incus server or in CI.
- New tests compare the data on master and slaves entry by entry after full and incremental sends and after `standalone`, and inject failures mid-send: dropped packets, a slave restarted while it receives, a full disk, a switched-off slave.
- `make test-distros` installs the packages on fresh Debian, Ubuntu, Fedora, Rocky and openSUSE; `make test-channels` tests `install.sh` and the APT and RPM repositories.
- [ADR-0001](adr/0001-pull-mode.md) proposes a pull mode.

### Known issues

- When a slave stops responding mid-send, the send is aborted after `send_idle_timeout`, but the next subvolume of that slave waits for about two minutes on the dead SSH connection before it fails. The next cycle recovers.

## [0.2.1] - 2026-11-05

### Fixed

- `install.sh` stopped with "no valid build provenance attestation" when an old `gh` without the `attestation` command (such as 2.46 from Debian) was logged in. It now skips the provenance check in that case, as it does without `gh`.

## [0.2.0] - 2026-11-05

This release fixes a critical vulnerability: the gRPC API was open to the network without authentication ([GHSA-c424-8r7c-ccf3](https://github.com/eleutherius/btrepl/security/advisories/GHSA-c424-8r7c-ccf3)). Read [Upgrading from 0.1.0](#upgrading-from-010) before you upgrade.

### Security

- The daemon listens on the Unix socket `/run/btrepl/btrepl.sock`, which only root can open, instead of `:50051` without authentication. It listens on TCP only with mutual TLS (`serve --tls-cert --tls-key --tls-client-ca`). The Python client supports both.
- The master verifies slave host keys against `ssh_known_hosts`; `add-slave` records the key of a new slave (#4).
- `add-slave` restricts the master's key on the slave to `btrepl ssh-filter` from the master's address (#4, #7).
- `btrfs receive` runs with `--chroot`, and snapshot directories are mode `0700` on the master and the slaves (#7).
- Updated `golang.org/x/crypto`, `google.golang.org/grpc` and `golang.org/x/net`. Releases are built with Go 1.26.10. CI runs govulncheck.
- `install.sh` stops when it cannot verify a download. Release files carry build provenance attestations (#8).

### Added

- `ssh_port`, and slaves as `host:port` (#4).
- `btrepl ssh-filter`, a forced command for the master's key on a slave (#4).
- `max_anchor_age` (#3), `ssh_command_timeout` and `send_idle_timeout` (#7).
- SSH keepalives: a slave that stops responding no longer stalls the cycle (#7).
- A run lock: the daemon and `btrepl run` never run cycles at the same time (#4).

### Changed

- Each cycle takes one snapshot per subvolume, whether or not the slaves are reachable, and sends the newest to every slave (#2).
- The incremental parent is matched by UUID instead of by name (#1).
- The daemon picks up a changed `interval` without a restart (#4).
- `standalone` promotes only complete received snapshots, and swaps them in without deleting the old subvolume first (#1).
- `init-master` and `add-slave` require `btrfs_root` to be the top level of a btrfs filesystem.
- Missing subvolumes on the master are created before snapshotting.

### Fixed

- An interrupted receive no longer blocks replication to that slave (#1).
- Local pruning keeps the last snapshot in common with each slave, so a slave that was offline catches up with an incremental send (#3).
- `btrepl run` failed with two or more slaves when two snapshots fell into the same second.

### Upgrading from 0.1.0

1. Upgrade the master and all slaves together: `ssh-filter` on a slave accepts only the commands of its own version.
2. On the master, run `btrepl add-slave -s <host>` once for each slave. It records the slave's host key if `known_hosts` does not have it (replication refuses unknown keys now) and restricts the master's key on the slave.
3. Clients of the gRPC API: connect to the socket on the node, through an SSH tunnel to it, or over mutual TLS. Port 50051 is closed. See [gRPC API](https://eleutherius.github.io/btrepl/grpc/).

## [0.1.0] - 2026-09-29

First release.
