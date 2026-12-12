#!/bin/sh
# btrepl installer.
#
#   curl -LsSf https://eleutherius.github.io/btrepl/install.sh | sh
#
# On Debian/Ubuntu, Fedora/RHEL/Rocky/Alma and openSUSE/SLES with systemd it
# adds the btrepl APT or RPM repository and installs the package, so btrepl
# updates with the rest of the system. The repositories are checked with the
# signing key in this script. Everywhere else (Arch, Alpine, no systemd), or
# when one of the settings below asks for it, it installs the release archive.
#
# Environment variables:
#   BTREPL_METHOD       auto (default), repo or archive
#   BTREPL_VERSION      release tag to install (default: latest), e.g. v0.2.0;
#                       implies archive
#   BTREPL_INSTALL_DIR  where to put the binary (default: /usr/local/bin);
#                       another directory implies archive
#   BTREPL_NO_DEPS=1    do not install btrfs-progs / openssh-client
#   BTREPL_NO_SERVICE=1 do not install/enable the systemd unit; implies archive
#   BTREPL_INSECURE_SKIP_VERIFY=1
#                       install an archive even if it cannot be verified
#                       (no SHA256SUMS, no sha256 tool, no provenance)
#
# Archives are checked against the release's SHA256SUMS, and against its
# build provenance attestation when an authenticated `gh` is available.
#
# Supports Debian/Ubuntu, RHEL/Fedora/Rocky/Alma, openSUSE/SLES, Arch, Alpine
# on amd64 and arm64.

set -eu

REPO="eleutherius/btrepl"
SITE="https://eleutherius.github.io/btrepl"
BINARY="btrepl"
VERSION="${BTREPL_VERSION:-latest}"
DEFAULT_INSTALL_DIR="/usr/local/bin"
INSTALL_DIR="${BTREPL_INSTALL_DIR:-$DEFAULT_INSTALL_DIR}"
METHOD="${BTREPL_METHOD:-auto}"
INSECURE="${BTREPL_INSECURE_SKIP_VERIFY:-0}"
UNIT_DIR="/etc/systemd/system"

# The key that signs the APT and RPM repositories. pages.yml refuses to
# publish the repositories with any other key.
# shellcheck disable=SC2034 # read by .github/workflows/pages.yml
REPO_KEY_FPR="C4C4E2F0B0307323F3C1974F10189E6C046BAC44"
REPO_KEY='-----BEGIN PGP PUBLIC KEY BLOCK-----

mDMEawLb0hYJKwYBBAHaRw8BAQdAumdF0qLG9vXn4d00Jr9XnjqjbXo82qJfSEtJ
dzhm0ty0FWJ0cmVwbCBBUFQgcmVwb3NpdG9yeYivBBMWCgBXFiEExMTi8LAwcyPz
wZdPEBiebARrrEQFAmsC29IbFIAAAAAABAAObWFudTIsMi41KzEuMTIsMCwzAhsD
BQsJCAcCAiICBhUKCQgLAgQWAgMBAh4HAheAAAoJEBAYnmwEa6xEXFUA/2Jgq0+g
7dl8M7KyFE3VmNBdWVOFOX/HRvJ1VIgOhpkKAQDS7686WhNLrAFxE5/cHHx3T1o6
/AfMyY6Ij7zciwyZAA==
=R59w
-----END PGP PUBLIC KEY BLOCK-----'

say() { printf 'btrepl-installer: %s\n' "$*"; }
err() { printf 'btrepl-installer: error: %s\n' "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

# ── privileges ────────────────────────────────────────────────────────────────

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    if has sudo; then
        SUDO="sudo"
    elif has doas; then
        SUDO="doas"
    else
        err "run as root or install sudo/doas"
    fi
fi

# ── platform detection ────────────────────────────────────────────────────────

[ "$(uname -s)" = "Linux" ] || err "only Linux is supported (got $(uname -s))"

case "$(uname -m)" in
    x86_64 | amd64) ARCH="amd64" ;;
    aarch64 | arm64) ARCH="arm64" ;;
    *) err "unsupported architecture: $(uname -m)" ;;
esac

# Source os-release in a subshell: it defines VERSION, which would clobber ours.
os_release() {
    # shellcheck disable=SC1091
    [ -r /etc/os-release ] && (. /etc/os-release && eval "printf '%s' \"\${$1:-}\"")
}
DISTRO_ID="$(os_release ID || true)"
DISTRO_LIKE="$(os_release ID_LIKE || true)"

detect_pkg_manager() {
    for id in $DISTRO_ID $DISTRO_LIKE; do
        case "$id" in
            debian | ubuntu) echo apt; return ;;
            fedora | rhel | centos | rocky | almalinux | ol | amzn)
                if has dnf; then echo dnf; else echo yum; fi
                return ;;
            opensuse* | sles | suse) echo zypper; return ;;
            arch | manjaro | endeavouros) echo pacman; return ;;
            alpine) echo apk; return ;;
        esac
    done
    # Unknown or missing os-release: fall back to whatever is on PATH.
    for pm in apt-get dnf yum zypper pacman apk; do
        if has "$pm"; then
            [ "$pm" = "apt-get" ] && pm="apt"
            echo "$pm"
            return
        fi
    done
    echo none
}

PKG_MANAGER="$(detect_pkg_manager)"

# ── dependencies ──────────────────────────────────────────────────────────────

install_deps() {
    need=""
    has btrfs || need="$need btrfs"
    has ssh || need="$need ssh"
    if [ -z "$need" ]; then
        return
    fi

    say "installing dependencies via $PKG_MANAGER:$need"
    # A missing package (e.g. btrfs-progs on RHEL/Rocky/Alma 8+, where it lives
    # in EPEL) should not stop the binary install, so only warn on failure.
    install_deps_with_pm || say "warning: failed to install dependencies; install btrfs-progs and an ssh client manually (RHEL-based: enable EPEL first)"
}

install_deps_with_pm() {
    case "$PKG_MANAGER" in
        apt)
            $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
            $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq btrfs-progs openssh-client
            ;;
        dnf) $SUDO dnf install -y -q btrfs-progs openssh-clients ;;
        yum) $SUDO yum install -y -q btrfs-progs openssh-clients ;;
        zypper) $SUDO zypper --non-interactive install btrfsprogs openssh-clients ;;
        pacman) $SUDO pacman -Sy --noconfirm --needed btrfs-progs openssh ;;
        apk) $SUDO apk add --no-cache btrfs-progs openssh-client ;;
        *) say "warning: unknown package manager, install btrfs-progs and an ssh client manually" ;;
    esac
}

# ── download ──────────────────────────────────────────────────────────────────

download() {
    # download <url> <dest>
    if has curl; then
        curl --proto '=https' --tlsv1.2 -fLsS "$1" -o "$2"
    elif has wget; then
        wget -q --https-only "$1" -O "$2"
    else
        err "curl or wget is required"
    fi
}

if [ "$VERSION" = "latest" ]; then
    BASE_URL="https://github.com/$REPO/releases/latest/download"
else
    BASE_URL="https://github.com/$REPO/releases/download/$VERSION"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT INT TERM

ARCHIVE="${BINARY}_linux_${ARCH}.tar.gz"

# ── verification ──────────────────────────────────────────────────────────────

unverified() {
    # unverified <reason>: stop, unless the user opted out of verification
    if [ "$INSECURE" = "1" ]; then
        say "warning: $1; installing anyway because BTREPL_INSECURE_SKIP_VERIFY=1"
    else
        err "$1 (set BTREPL_INSECURE_SKIP_VERIFY=1 to install without verification)"
    fi
}

sha256_check() {
    # sha256_check: verify the "hash  file" lines on stdin, in the current dir
    if has sha256sum; then
        sha256sum -c - >/dev/null
    else
        shasum -a 256 -c - >/dev/null
    fi
}

SUMS_OK=0
fetch_sums() {
    if ! download "$BASE_URL/SHA256SUMS" "$TMP/SHA256SUMS" 2>/dev/null; then
        unverified "SHA256SUMS not found in the release"
        return
    fi
    if ! has sha256sum && ! has shasum; then
        unverified "neither sha256sum nor shasum is installed"
        return
    fi
    SUMS_OK=1
}

# gh before 2.49 has no attestation command, and the check needs a login.
USE_GH=0
if has gh && gh attestation verify --help >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    USE_GH=1
fi

verify() {
    # verify <file in $TMP>: checksum and build provenance
    if [ "$SUMS_OK" = "1" ]; then
        line=$(grep " $1\$" "$TMP/SHA256SUMS" || true)
        if [ -z "$line" ]; then
            unverified "$1 is not listed in SHA256SUMS"
        else
            (cd "$TMP" && printf '%s\n' "$line" | sha256_check) || err "checksum mismatch for $1"
            say "checksum OK: $1"
        fi
    fi
    if [ "$USE_GH" = "1" ]; then
        if gh attestation verify "$TMP/$1" --repo "$REPO" >/dev/null 2>&1; then
            say "build provenance OK: $1"
        else
            unverified "no valid build provenance attestation for $1 from $REPO"
        fi
    fi
}

# ── repository install ────────────────────────────────────────────────────────

has_systemd() { has systemctl && [ -d /run/systemd/system ]; }

choose_method() {
    case "$METHOD" in
        repo | archive) echo "$METHOD"; return ;;
        auto) ;;
        *) err "BTREPL_METHOD must be auto, repo or archive, not $METHOD" ;;
    esac
    # The packages install to /usr/local/bin and start the service, and their
    # scripts need systemd; anything else is done from the archive.
    if [ "$VERSION" != "latest" ] || [ "$INSTALL_DIR" != "$DEFAULT_INSTALL_DIR" ] \
        || [ "${BTREPL_NO_SERVICE:-0}" = "1" ] || ! has_systemd; then
        echo archive
        return
    fi
    case "$PKG_MANAGER" in
        apt | dnf | yum | zypper) echo repo ;;
        *) echo archive ;;
    esac
}

install_repo() {
    printf '%s\n' "$REPO_KEY" > "$TMP/btrepl.asc"
    case "$PKG_MANAGER" in
        apt)
            say "adding the APT repository $SITE/apt"
            # apt reads an armored .asc key only with gnupg installed, which
            # minimal systems lack: write the binary key, decoded with base64.
            sed -e '1,/^$/d' -e '/^=/d' -e '/^-----END/d' "$TMP/btrepl.asc" | base64 -d > "$TMP/btrepl.gpg"
            $SUDO install -d -m 755 /etc/apt/keyrings
            $SUDO install -m 644 "$TMP/btrepl.gpg" /etc/apt/keyrings/btrepl.gpg
            echo "deb [signed-by=/etc/apt/keyrings/btrepl.gpg] $SITE/apt stable main" \
                | $SUDO tee /etc/apt/sources.list.d/btrepl.list >/dev/null
            $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
            $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$BINARY"
            ;;
        dnf | yum | zypper)
            say "adding the RPM repository $SITE/rpm"
            key=/etc/pki/rpm-gpg/RPM-GPG-KEY-btrepl
            $SUDO install -d -m 755 /etc/pki/rpm-gpg
            $SUDO install -m 644 "$TMP/btrepl.asc" "$key"
            $SUDO rpm --import "$key"
            repodir=/etc/yum.repos.d
            [ "$PKG_MANAGER" = "zypper" ] && repodir=/etc/zypp/repos.d
            printf '[btrepl]\nname=btrepl\nbaseurl=%s/rpm\nenabled=1\nrepo_gpgcheck=1\ngpgcheck=0\ngpgkey=file://%s\ntype=rpm-md\n' \
                "$SITE" "$key" | $SUDO tee "$repodir/btrepl.repo" >/dev/null
            case "$PKG_MANAGER" in
                dnf) $SUDO dnf install -y -q "$BINARY" ;;
                yum) $SUDO yum install -y -q "$BINARY" ;;
                zypper)
                    $SUDO zypper --non-interactive --gpg-auto-import-keys refresh btrepl
                    $SUDO zypper --non-interactive install "$BINARY"
                    ;;
            esac
            ;;
        *) err "no APT or RPM package manager here; use BTREPL_METHOD=archive" ;;
    esac
    say "installed the $BINARY package; it updates with the system packages"
}

# ── archive install ───────────────────────────────────────────────────────────

install_archive() {
    say "downloading $ARCHIVE ($VERSION)"
    fetch_sums
    if [ "$USE_GH" = "0" ]; then
        say "no logged-in gh with the attestation command: skipping the build provenance check"
    fi
    if download "$BASE_URL/$ARCHIVE" "$TMP/$ARCHIVE" 2>/dev/null; then
        verify "$ARCHIVE"
        mkdir "$TMP/x"
        tar -xzf "$TMP/$ARCHIVE" -C "$TMP/x"
        bin="$TMP/x/$BINARY"
        unit="$TMP/x/$BINARY.service"
    else
        # Releases up to v0.3.0 have the binary and the unit as separate files.
        legacy="${BINARY}_linux_${ARCH}"
        say "no $ARCHIVE in $VERSION, downloading $legacy"
        download "$BASE_URL/$legacy" "$TMP/$legacy" || err "failed to download $BASE_URL/$legacy"
        verify "$legacy"
        bin="$TMP/$legacy"
        unit=""
    fi

    # Download and verify everything before installing anything.
    service=0
    if [ "${BTREPL_NO_SERVICE:-0}" != "1" ]; then
        if has_systemd; then
            if [ -z "$unit" ]; then
                download "$BASE_URL/$BINARY.service" "$TMP/$BINARY.service" \
                    || err "failed to download $BINARY.service"
                verify "$BINARY.service"
                unit="$TMP/$BINARY.service"
            fi
            # The unit hardcodes /usr/local/bin; follow a custom install dir.
            sed "s|/usr/local/bin/$BINARY|$INSTALL_DIR/$BINARY|" "$unit" > "$TMP/$BINARY.service.out"
            service=1
        else
            say "systemd not detected, skipping service install"
        fi
    fi

    $SUDO mkdir -p "$INSTALL_DIR"
    $SUDO install -m 755 "$bin" "$INSTALL_DIR/$BINARY"
    say "installed $INSTALL_DIR/$BINARY"

    if [ "$service" = "1" ]; then
        install_service
    fi
}

install_service() {
    $SUDO install -m 644 "$TMP/$BINARY.service.out" "$UNIT_DIR/$BINARY.service"
    $SUDO systemctl daemon-reload
    $SUDO systemctl enable "$BINARY.service"
    $SUDO systemctl restart "$BINARY.service"
    say "systemd unit $BINARY.service enabled and started"
}

main() {
    method="$(choose_method)"
    say "platform: linux/$ARCH, distro: ${DISTRO_ID:-unknown}, package manager: $PKG_MANAGER, method: $method"

    if [ "${BTREPL_NO_DEPS:-0}" != "1" ]; then
        install_deps
    fi

    if [ "$method" = "repo" ]; then
        install_repo
    else
        install_archive
    fi

    say "done. Next: $BINARY init-master  (see $SITE/getting-started/)"
}

main
