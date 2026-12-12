# Installation

## Requirements

- Linux with btrfs
- `btrfs-progs` installed on master **and** slaves
- On every node, `btrfs_root` (default `/btrfs`) must be a mount point of the **top level** of a btrfs filesystem (`subvolid=5`), not a directory on the root filesystem or a mounted subvolume. Incremental `btrfs receive` cannot find the parent snapshot otherwise. `init-master` and `add-slave` check this. Check it yourself with `findmnt -no FSTYPE,OPTIONS /btrfs`: it should print `btrfs` and `subvol=/`.
- Passwordless SSH access from master to each slave (key-based, default: `/root/.ssh/id_ed25519`). See [SSH access](ssh.md) for host keys, ports and restricting the key
- Go 1.21+ to build from source

## Install script (recommended)

```bash
curl -LsSf https://eleutherius.github.io/btrepl/install.sh | sh
```

or with `wget`:

```bash
wget -qO- https://eleutherius.github.io/btrepl/install.sh | sh
```

The script works on Debian/Ubuntu, Fedora/RHEL/Rocky/Alma, openSUSE/SLES, Arch and Alpine, on `amd64` and `arm64`. It installs `btrfs-progs` and an SSH client with the distro package manager, then installs btrepl in one of two ways:

- **From the repository** on Debian/Ubuntu, Fedora/RHEL and openSUSE with systemd: it adds the [APT](#apt-repository-debian-ubuntu) or [RPM](#rpm-repository-fedora-rhel-opensuse) repository and installs the `btrepl` package, which installs `btrepl.service` and enables and starts it. From then on btrepl updates with the rest of the system (`apt upgrade`, `dnf upgrade`, `zypper update`). The repository's signing key is embedded in the script, so the script does not trust a key downloaded from the same site.
- **From the release archive** everywhere else (Arch, Alpine, systems without systemd), or when you pin a version, choose another install directory or skip the service: it downloads `btrepl_linux_<arch>.tar.gz` from the GitHub release, verifies it, installs the binary to `/usr/local/bin/btrepl` and, on systemd hosts, installs `btrepl.service` and enables and starts it.

It needs root. When run as a regular user it calls `sudo` (or `doas`).

Options are passed as environment variables:

| Variable | Default | Description |
|---|---|---|
| `BTREPL_METHOD` | `auto` | `repo` or `archive` to choose the way instead of the script |
| `BTREPL_VERSION` | `latest` | Release tag to install, e.g. `v0.2.0`. Installs from the archive |
| `BTREPL_INSTALL_DIR` | `/usr/local/bin` | Where to put the binary. Another directory installs from the archive |
| `BTREPL_NO_DEPS` | unset | Set to `1` to skip installing `btrfs-progs` / SSH client |
| `BTREPL_NO_SERVICE` | unset | Set to `1` to skip installing the systemd unit. Installs from the archive |
| `BTREPL_INSECURE_SKIP_VERIFY` | unset | Set to `1` to install an archive even if it cannot be verified. A checksum mismatch always stops the install |

Example: pin a version and skip the service:

```bash
curl -LsSf https://eleutherius.github.io/btrepl/install.sh \
  | BTREPL_VERSION=v0.2.0 BTREPL_NO_SERVICE=1 sh
```

To read the script before running it:

```bash
curl -LsSf https://eleutherius.github.io/btrepl/install.sh -o install.sh
less install.sh
sh install.sh
```

!!! note "RHEL, Rocky and Alma 8+"
    These distros do not ship `btrfs-progs` in their base repos, and their kernels do not support btrfs. The script prints a warning and installs `btrepl` anyway. Enable [EPEL](https://docs.fedoraproject.org/en-US/epel/) (and use a btrfs-capable kernel) before running it.

### Verification

Packages from the repository are verified by the package manager against the repository signature, with the key embedded in the script.

An archive is checked against the release's `SHA256SUMS`; the script stops if the file is missing from it, the checksum does not match, or neither `sha256sum` nor `shasum` is installed. When [`gh`](https://cli.github.com/) 2.49 or later is installed and logged in, it also checks the [build provenance attestation](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations): proof that the file was built by this repository's release workflow from a tagged commit. Releases up to v0.3.0 have no archives; for them the script downloads the binary and the unit as separate files.

## Verifying a download

Checksums detect a damaged download, but they come from the same release as the files. The attestation shows who built the file:

```bash
sha256sum -c --ignore-missing SHA256SUMS
gh attestation verify btrepl_linux_amd64.tar.gz --repo eleutherius/btrepl
```

Attestations exist for releases from v0.2.0 on. They cover the archives (the binaries and the unit up to v0.3.0) and the `.deb` and `.rpm` packages. `install.sh` is not a release file: the site serves it as of the latest release tag, and the workflow that builds the site attests it, so you can check it the same way:

```bash
curl -LsSfO https://eleutherius.github.io/btrepl/install.sh
gh attestation verify install.sh --repo eleutherius/btrepl
```

## APT repository (Debian / Ubuntu)

Packages for `amd64` and `arm64` are published to a signed APT repository, so `btrepl` updates with the rest of the system:

```bash
sudo install -d -m 755 /etc/apt/keyrings
curl -fsSL https://eleutherius.github.io/btrepl/apt/btrepl.gpg \
  | sudo tee /etc/apt/keyrings/btrepl.gpg >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/btrepl.gpg] https://eleutherius.github.io/btrepl/apt stable main" \
  | sudo tee /etc/apt/sources.list.d/btrepl.list
sudo apt update
sudo apt install btrepl
```

Check that the key fingerprint is `C4C4 E2F0 B030 7323 F3C1 974F 1018 9E6C 046B AC44` (`gpg --show-keys /etc/apt/keyrings/btrepl.gpg`). The package depends on `btrfs-progs` and `openssh-client`, installs the binary and `btrepl.service`, then enables and starts the service. The repository keeps every release, so you can pin an older one with `apt install btrepl=<version>`.

## RPM repository (Fedora / RHEL / openSUSE)

The same packages are published to a signed RPM repository for `dnf`, `yum` and `zypper`:

```bash
# Fedora, RHEL, Rocky, Alma
sudo curl -fsSL https://eleutherius.github.io/btrepl/rpm/btrepl.repo \
  -o /etc/yum.repos.d/btrepl.repo
sudo dnf install btrepl

# openSUSE, SLES
sudo zypper addrepo https://eleutherius.github.io/btrepl/rpm/btrepl.repo
sudo zypper install btrepl
```

On the first install the package manager asks you to accept the repository key: check that its fingerprint is `C4C4 E2F0 B030 7323 F3C1 974F 1018 9E6C 046B AC44`. The repository metadata is signed and lists the checksum of every package, so each package is verified through it (`repo_gpgcheck=1`). The packages themselves are not signed. `btrfs-progs` is not pulled in, because the package name differs between distros (on RHEL-based systems it comes from EPEL), so install it separately.

## Release files

Each [release](https://github.com/eleutherius/btrepl/releases) contains, for `amd64` and `arm64`:

- `btrepl_linux_<arch>.tar.gz`: the binary, `btrepl.service`, the license and the README, for any distro;
- `.deb` and `.rpm` packages, the same ones the repositories serve;
- `SHA256SUMS` for all of them.

```bash
# any distro
tar -xzf btrepl_linux_amd64.tar.gz
sudo install -m 755 btrepl /usr/local/bin/btrepl
sudo install -m 644 btrepl.service /etc/systemd/system/btrepl.service

# Debian / Ubuntu
sudo apt install ./btrepl_<version>_amd64.deb

# Fedora / RHEL / openSUSE
sudo dnf install ./btrepl_<version>_amd64.rpm
```

The `.rpm` does not pull in `btrfs-progs`, because the package name differs between distros, so install it separately.

## Build from source

Requires Go 1.21+. The Go module lives in `src/btrepl/`:

```bash
git clone https://github.com/eleutherius/btrepl
cd btrepl
go -C src/btrepl build -o /usr/local/bin/btrepl ./cmd/btrepl

# or build release binaries and packages into build/
make packages
```

Next: [Getting started](getting-started.md).
