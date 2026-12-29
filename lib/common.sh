# shellcheck shell=bash
# Shared helpers for the tools in bin/. Sourced, never run.

PKGS_ROOT=${PKGS_ROOT:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}
# The tooling's own data (reserved names, licences) always comes from this
# checkout, even when PKGS_ROOT points at a test fixture.
PKGS_TOOLS=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

die() {
    printf '%s: %s\n' "${0##*/}" "$*" >&2
    exit 1
}

note() {
    printf '%s: %s\n' "${0##*/}" "$*" >&2
}

# Every recipe directory name, sorted.
list_recipes() {
    local d
    for d in "$PKGS_ROOT"/pkgbuilds/*/; do
        [[ -d $d ]] || continue
        d=${d%/}
        printf '%s\n' "${d##*/}"
    done
}

# Print a recipe's variables as one JSON object. The PKGBUILD is sourced in
# a clean bash with no environment, the same way makepkg reads it; recipes
# are reviewed code in this repository, never input from outside it.
recipe_json() {
    local dir=$1
    [[ -f $dir/PKGBUILD ]] || die "$dir has no PKGBUILD"
    (
        cd "$dir" || exit 1
        # shellcheck disable=SC2016  # expanded by the inner bash
        env -i PATH=/usr/bin:/bin CARCH=x86_64 bash --noprofile --norc -c '
            set -e
            source ./PKGBUILD >/dev/null
            arr() {
                local name=$1
                local -n ref=$name 2>/dev/null || { printf "[]"; return; }
                if [[ ${#ref[@]} -eq 0 ]]; then printf "[]"; return; fi
                printf "%s\0" "${ref[@]}" | jq -Rs "split(\"\u0000\") | .[:-1]"
            }
            out="{}"
            for v in pkgname arch license depends makedepends checkdepends optdepends \
                     depends_x86_64 makedepends_x86_64 checkdepends_x86_64 optdepends_x86_64 \
                     depends_aarch64 makedepends_aarch64 checkdepends_aarch64 optdepends_aarch64 \
                     provides replaces conflicts validpgpkeys options \
                     provides_x86_64 replaces_x86_64 conflicts_x86_64 \
                     provides_aarch64 replaces_aarch64 conflicts_aarch64 \
                     source source_x86_64 source_aarch64 \
                     sha256sums sha256sums_x86_64 sha256sums_aarch64 \
                     sha512sums sha512sums_x86_64 sha512sums_aarch64 \
                     b2sums b2sums_x86_64 b2sums_aarch64 md5sums sha1sums \
                     md5sums_x86_64 md5sums_aarch64 sha1sums_x86_64 sha1sums_aarch64; do
                out=$(jq -c --arg k "$v" --argjson a "$(arr "$v")" ". + {(\$k): \$a}" <<<"$out")
            done
            jq -c --arg pkgver "${pkgver-}" --arg pkgrel "${pkgrel-}" --arg epoch "${epoch-}" \
                ". + {pkgver: \$pkgver, pkgrel: \$pkgrel, epoch: \$epoch}" <<<"$out"
        '
    )
}

# The full version makepkg gives a recipe: [epoch:]pkgver-pkgrel.
recipe_version() {
    jq -r 'if .epoch != "" then "\(.epoch):" else "" end + "\(.pkgver)-\(.pkgrel)"' <<<"$1"
}

# shellcheck source=data/build.conf
source "$PKGS_TOOLS/data/build.conf"

# Only inside a throwaway container: the build and install test rewrite
# pacman's mirror list and move every package to the snapshot day, which
# must never happen to a real machine, even one running Arch as root.
in_arch_container() {
    [[ -f /etc/arch-release ]] && ((EUID == 0)) || return 1
    [[ -e /.dockerenv || -e /run/.containerenv ]]
}

# Point pacman at the snapshot day and move this container to it. Runs in
# a throwaway container only.
use_snapshot() {
    in_arch_container || die "use_snapshot runs as root in an Arch container"
    [[ $SNAPSHOT =~ ^[0-9]{4}/[0-9]{2}/[0-9]{2}$ ]] || die "data/build.conf has no valid SNAPSHOT"
    local u
    {
        printf '# Simurvan packages: Arch snapshot %s\n' "$SNAPSHOT"
        for u in "$ARCHIVE_URL" $ARCHIVE_MIRRORS; do
            # shellcheck disable=SC2016  # pacman's own variables
            printf 'Server = %s/%s/$repo/os/$arch\n' "$u" "$SNAPSHOT"
        done
    } >/etc/pacman.d/mirrorlist
    # No partial downloads of a different day: the container's own
    # newer packages are moved back to the snapshot (-uu).
    for _ in 1 2 3; do
        pacman -Syyuu --noconfirm --noprogressbar && return 0
        sleep 15
    done
    die "moving this container to snapshot $SNAPSHOT failed"
}

# pacman -S with retries (the archive is sometimes slow).
pacman_install() {
    for _ in 1 2 3; do
        pacman -S --noconfirm --needed --noprogressbar "$@" && return 0
        sleep 15
    done
    die "pacman -S $* failed"
}

# Is this file an ELF object? (no `file` needed)
is_elf() {
    [[ -f $1 && ! -L $1 ]] && [[ $(head -c4 -- "$1" 2>/dev/null | od -An -c | tr -d ' ') == '177ELF' ]]
}

# provides= and replaces= entries of a package (its .PKGINFO on stdin) that
# name a package the snapshot's repositories carry, as FIELD:NAME. A recipe
# here may add names, never take one the base system already answers to:
# replaces=(gnupg) would swap every machine's gnupg on the next pacman -Syu.
snapshot_claims() {
    local key value name own=""
    local -a claims=()
    while IFS= read -r line; do
        key=${line%% = *} value=${line#* = }
        case $key in
            pkgname) own=$value ;;
            provides | replaces) claims+=("$key:${value%%[<>=]*}") ;;
        esac
    done
    for c in "${claims[@]}"; do
        name=${c#*:}
        [[ -n $name && $name != "$own" ]] || continue
        if pacman -Sp --print-format '%r/%n' "$name" >/dev/null 2>&1; then
            printf '%s\n' "$c"
        fi
    done
}

# The Arch container image leaves out man pages, docs and locales
# (NoExtract in pacman.conf). A machine installs them, so the install test
# must too, or pacman -Qkk reports the package's own files as missing.
pacman_extract_everything() {
    local conf=${1:-/etc/pacman.conf}
    sed -i -E '/^[[:space:]]*NoExtract[[:space:]]*=/d' "$conf"
}

# From `ldd -r FILE` output on stdin, the undefined symbols FILE itself
# needs (ldd also lists those of every library it loads, each with its own
# path in parentheses).
ldd_own_undefined() {
    local file=$1 line sym obj
    while IFS= read -r line; do
        [[ $line == "undefined symbol: "* ]] || continue
        sym=${line#undefined symbol: }
        obj=${sym##*$'\t'(}
        obj=${obj%)}
        sym=${sym%%$'\t'*}
        sym=${sym%%, version *} # ldd: "sym, version V"
        [[ $obj == "$file" ]] && printf '%s\n' "$sym"
    done
    return 0
}

# The undefined symbols from `ldd -r PROGRAM` (on stdin) that stop the
# program from starting: its own, and those of a library it loads that
# binds now (BIND_NOW or NOW: the loader resolves every symbol at load).
# A lazily bound library's are left out: only a call into them would fail,
# and the library's own check notes them.
ldd_fatal_undefined() {
    local file=$1 line sym obj dyn rels
    declare -A bindnow=()
    while IFS= read -r line; do
        [[ $line == "undefined symbol: "* ]] || continue
        sym=${line#undefined symbol: }
        obj=${sym##*$'\t'(}
        obj=${obj%)}
        sym=${sym%%$'\t'*}
        sym=${sym%%, version *} # ldd: "sym, version V"
        if [[ $obj == "$file" ]]; then
            printf '%s\n' "$sym"
            continue
        fi
        if [[ -z ${bindnow[$obj]-} ]]; then
            bindnow[$obj]=no
            # Read whole, then matched: no pipe into grep -q under pipefail.
            dyn=$(readelf -dW "$obj" 2>/dev/null || true)
            grep -qE '\((FLAGS|FLAGS_1)\).*\b(BIND_NOW|NOW)\b' <<<"$dyn" && bindnow[$obj]=yes
        fi
        if [[ ${bindnow[$obj]} == yes ]]; then
            printf '%s\n' "$sym"
            continue
        fi
        # Lazily bound: only a call through the PLT (JUMP_SLOT) waits for its
        # first use; a data reference (GLOB_DAT, 64, COPY...) is resolved at
        # startup and stops the program just the same.
        # Dynamic relocations only (-D): static ones kept by --emit-relocs
        # are never applied at load.
        rels=$(readelf -rW -D "$obj" 2>/dev/null || true)
        # readelf names a versioned symbol sym@V (or sym@@V): compare names.
        awk -v s="$sym" '{ n = $5; sub(/@.*/, "", n) } n == s && $3 !~ /JUMP_SLOT/ { x = 1 } END { exit !x }' <<<"$rels" &&
            printf '%s\n' "$sym"
    done
    return 0
}

# The version in a tag: the first group of a match of the whole-tag regex
# (empty when the tag does not match).
tag_version() {
    jq -nr --arg re "$1" --arg tag "$2" '$tag | if test($re) then match($re).captures[0].string // empty else empty end'
}

# 24h / 3d in seconds (decimal: 08h is 8 hours).
duration_seconds() {
    case $1 in
        *h) printf '%d\n' $((10#${1%h} * 3600)) ;;
        *d) printf '%d\n' $((10#${1%d} * 86400)) ;;
        *) return 1 ;;
    esac
}
