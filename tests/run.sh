#!/usr/bin/env bash
# Tests for the tooling: each case builds a small recipe tree, runs a tool
# on it, and checks the exit status and the message.
#
#   tests/run.sh
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pass=0 failed=0

# A recipe that passes every check.
good_recipe() {
    local root=$1 name=${2:-hello}
    mkdir -p "$root/pkgbuilds/$name" "$root/keys/pgp"
    cat >"$root/pkgbuilds/$name/PKGBUILD" <<PKG
pkgname=$name
pkgver=1.2.3
pkgrel=1
arch=(x86_64)
license=(MIT)
source=("$name-\$pkgver.tar.gz::https://example.org/$name/archive/v\$pkgver.tar.gz" local.conf)
sha256sums=('$(printf 'a%.0s' {1..64})' '$(printf 'b%.0s' {1..64})')
PKG
    printf 'x\n' >"$root/pkgbuilds/$name/local.conf"
    cat >"$root/pkgbuilds/$name/meta.json" <<'JSON'
{
  "license": "MIT",
  "redistributable": true,
  "license_evidence": "https://example.org/LICENSE",
  "upstream": {"type": "github-release", "repo": "example/hello", "version_regex": "^v([0-9.]+)$"},
  "release_ring": "normal",
  "auto_merge": false,
  "rebuild_on": []
}
JSON
}

# case NAME EXPECTED_STATUS EXPECTED_TEXT -- then a function body that
# mutates "$root" and the command to run.
run_case() {
    local title=$1 want=$2 text=$3 setup=$4
    shift 4
    local root=$tmp/$pass-$failed-$RANDOM
    mkdir -p "$root"
    good_recipe "$root"
    (cd "$root" && eval "$setup")
    local out status=0
    out=$(cd "$root" && PKGS_ROOT=$root "$@" 2>&1) || status=$?
    if [[ $status -eq $want && $out == *"$text"* ]]; then
        pass=$((pass + 1))
        printf 'ok   %s\n' "$title"
    else
        failed=$((failed + 1))
        printf 'FAIL %s (status %s, wanted %s and "%s")\n%s\n' "$title" "$status" "$want" "$text" "$out"
    fi
}

C=$here/bin/check
R=pkgbuilds/hello

run_case "good recipe passes" 0 "ok: 1 recipe(s) checked" ":" "$C"
run_case "licence not in the list" 1 "not redistributable here" \
    "sed -i 's/\"MIT\"/\"LicenseRef-Proprietary\"/' $R/meta.json; sed -i 's/(MIT)/(LicenseRef-Proprietary)/' $R/PKGBUILD" "$C"
run_case "redistributable false" 1 "must say \"redistributable\": true" \
    "sed -i 's/\"redistributable\": true/\"redistributable\": false/' $R/meta.json" "$C"
run_case "licence evidence missing" 1 "license_evidence" \
    "sed -i '/license_evidence/d' $R/meta.json" "$C"
run_case "meta licence not in PKGBUILD" 1 "does not name 'MIT'" \
    "sed -i 's/(MIT)/(Apache-2.0)/' $R/PKGBUILD" "$C"
run_case "download without checksum" 1 "download without a checksum" \
    "sed -i \"s/^sha256sums=('a*'/sha256sums=('SKIP'/\" $R/PKGBUILD" "$C"
run_case "checksum count" 1 "has 1 entries for 2 sources" \
    "sed -i \"s/ 'b*')/)/\" $R/PKGBUILD" "$C"
run_case "md5 refused" 1 "too weak" \
    "echo \"md5sums=('x' 'y')\" >>$R/PKGBUILD" "$C"
run_case "plain http refused" 1 "must be https" \
    "sed -i 's|https://example.org|http://example.org|' $R/PKGBUILD" "$C"
run_case "moving name refused" 1 "moving name" \
    "sed -i 's|archive/v\$pkgver.tar.gz|releases/latest/download/x.tar.gz|' $R/PKGBUILD" "$C"
run_case "git without pin" 1 "must be pinned" \
    "sed -i 's|\"hello-\$pkgver.tar.gz::https://example.org/hello/archive/v\$pkgver.tar.gz\"|\"git+https://example.org/hello.git\"|' $R/PKGBUILD" "$C"
run_case "git by commit may skip" 0 "ok:" \
    "sed -i -e 's|\"hello-\$pkgver.tar.gz::https://example.org/hello/archive/v\$pkgver.tar.gz\"|\"git+https://example.org/hello.git#commit=$(printf 'c%.0s' {1..40})\"|' -e \"s/^sha256sums=('a*'/sha256sums=('SKIP'/\" $R/PKGBUILD" "$C"
run_case "git by tag needs checksum" 1 "tags can move" \
    "sed -i -e 's|\"hello-\$pkgver.tar.gz::https://example.org/hello/archive/v\$pkgver.tar.gz\"|\"git+https://example.org/hello.git#tag=v1\"|' -e \"s/^sha256sums=('a*'/sha256sums=('SKIP'/\" $R/PKGBUILD" "$C"
run_case "missing local file" 1 "local source local.conf is not in the recipe directory" \
    "rm $R/local.conf" "$C"
run_case "key not vendored" 1 "is not vendored" \
    "echo \"validpgpkeys=('$(printf 'A%.0s' {1..40})')\" >>$R/PKGBUILD" "$C"
run_case "short key id refused" 1 "full 40-character" \
    "echo \"validpgpkeys=('ABCD1234')\" >>$R/PKGBUILD" "$C"
run_case "orphan key refused" 1 "not named by any recipe" \
    "touch keys/pgp/$(printf 'B%.0s' {1..40}).asc" "$C"
run_case "pkgname must match directory" 1 "must equal its directory name" \
    "sed -i 's/^pkgname=hello/pkgname=other/' $R/PKGBUILD" "$C"
run_case "split package refused" 1 "one recipe builds one package" \
    "sed -i 's/^pkgname=hello/pkgname=(hello hello-extra)/' $R/PKGBUILD" "$C"
run_case "keyring cannot be provided" 1 "belongs to the OS" \
    "echo \"provides=('simurvan-keyring=9')\" >>$R/PKGBUILD" "$C"
run_case "keyring cannot be replaced" 1 "belongs to the OS" \
    "echo \"replaces=(pacman)\" >>$R/PKGBUILD" "$C"
run_case "two recipes for one name" 1 "already built, provided or replaced" \
    "$(declare -f good_recipe); good_recipe . other; echo \"provides=(hello)\" >>pkgbuilds/other/PKGBUILD" "$C"
run_case "aarch64 not wired yet" 1 "aarch64 builds are not wired" \
    "sed -i 's/^arch=(x86_64)/arch=(x86_64 aarch64)/' $R/PKGBUILD" "$C"
run_case "version regex must be anchored" 1 "match the whole tag" \
    "sed -i 's/\"\\^v/\"v/' $R/meta.json" "$C"
run_case "upstream none needs reason" 1 "needs upstream.reason" \
    "jq '.upstream = {\"type\": \"none\"}' $R/meta.json >m && mv m $R/meta.json" "$C"
run_case "bad min_release_age" 1 "min_release_age" \
    "jq '.upstream.min_release_age = \"soon\"' $R/meta.json >m && mv m $R/meta.json" "$C"
run_case "bad release ring" 1 "release_ring" \
    "jq '.release_ring = \"turbo\"' $R/meta.json >m && mv m $R/meta.json" "$C"
run_case "broken PKGBUILD" 1 "could not be read" \
    "echo 'if then' >>$R/PKGBUILD" "$C"

# check-bump: a changed recipe needs a higher version.
B=$here/bin/check-bump
gitinit="git init -q && git -c user.name=t -c user.email=t@t add -A && git -c user.name=t -c user.email=t@t commit -qm base && git branch -q base"
commit="git -c user.name=t -c user.email=t@t commit -qam change"
run_case "bump: change without bump fails" 1 "bump pkgrel" \
    "$gitinit; echo '# x' >>$R/PKGBUILD; $commit" "$B" base
run_case "bump: pkgrel bump passes" 0 "bumped hello 1.2.3-1 -> 1.2.3-2" \
    "$gitinit; sed -i 's/^pkgrel=1/pkgrel=2/' $R/PKGBUILD; $commit" "$B" base
run_case "bump: meta.json alone needs no bump" 0 "" \
    "$gitinit; sed -i 's/\"auto_merge\": false/\"auto_merge\": true/' $R/meta.json; $commit" "$B" base

# check-package on hand-made archives (needs bsdtar).
if command -v bsdtar >/dev/null; then
    P=$here/bin/check-package
    mkpkg='mkdir -p p/usr/bin && printf "#!/bin/sh\n" >p/usr/bin/hello && printf "pkgname = hello\n" >p/.PKGINFO && : >p/.BUILDINFO && : >p/.MTREE'
    tarit='bsdtar --uid 0 --gid 0 --uname root --gname root -cf hello.pkg.tar.zst --zstd -C p .PKGINFO .BUILDINFO .MTREE usr'
    run_case "package: root-owned passes" 0 "ok: 1 package" "$mkpkg && $tarit" "$P" hello.pkg.tar.zst
    run_case "package: setuid refused" 1 "setuid" "$mkpkg && chmod 4755 p/usr/bin/hello && $tarit" "$P" hello.pkg.tar.zst
    run_case "package: non-root owner refused" 1 "not root:root" \
        "$mkpkg && bsdtar --uid 1000 --gid 1000 --uname builder --gname builder -cf hello.pkg.tar.zst --zstd -C p .PKGINFO .BUILDINFO .MTREE usr" "$P" hello.pkg.tar.zst
    run_case "package: world-writable refused" 1 "writable by everyone" "$mkpkg && chmod 0777 p/usr/bin/hello && $tarit" "$P" hello.pkg.tar.zst
    run_case "package: /usr/local refused" 1 "must not install to" \
        "$mkpkg && mkdir -p p/usr/local && : >p/usr/local/x && $tarit" "$P" hello.pkg.tar.zst
    run_case "package: keyring claim refused" 1 "belongs to the OS" \
        "$mkpkg && printf 'pkgname = hello\nprovides = simurvan-keyring\n' >p/.PKGINFO && $tarit" "$P" hello.pkg.tar.zst
    run_case "package: no BUILDINFO refused" 1 "has no .BUILDINFO" \
        "$mkpkg && bsdtar --uid 0 --gid 0 --uname root --gname root -cf hello.pkg.tar.zst --zstd -C p .PKGINFO .MTREE usr" "$P" hello.pkg.tar.zst
fi

# lib/common.sh helpers used by the install test.
unit() {
    local title=$1 want=$2 got=$3
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1)); printf 'ok   %s\n' "$title"
    else
        failed=$((failed + 1)); printf 'FAIL %s\nwanted: %q\ngot:    %q\n' "$title" "$want" "$got"
    fi
}
conf=$tmp/pacman.conf
printf '[options]\nNoExtract  = usr/share/man/* usr/share/doc/*\nNoExtract = usr/share/locale/*\nHoldPkg = pacman\n' >"$conf"
got=$(PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; pacman_extract_everything "$2" && cat "$2"' _ "$here" "$conf")
unit "install test container extracts every file (no NoExtract)" $'[options]\nHoldPkg = pacman' "$got"
sample=$'\tlibfoo.so.1 => /opt/x/lib/libfoo.so.1 (0x1)\nundefined symbol: own_sym\t(/opt/x/bin/prog)\nundefined symbol: ff_hevc_decode_nal_sei\t(/opt/x/lib/libavcodec.so.62)\nundefined symbol: other_own\t(/opt/x/bin/prog)'
got=$(PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; ldd_own_undefined /opt/x/bin/prog <<<"$2"' _ "$here" "$sample")
unit "ldd -r: a program's own undefined symbols, not its libraries'" $'own_sym\nother_own' "$got"
got=$(PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; ldd_own_undefined /opt/x/lib/libavcodec.so.62 <<<"$2"' _ "$here" "$sample")
unit "ldd -r: a library's own undefined symbols" "ff_hevc_decode_nal_sei" "$got"

# Review round 1 (CodeRabbit on #1).
run_case "replaces is part of ownership" 1 "already built, provided or replaced" \
    "$(declare -f good_recipe); good_recipe . other; echo \"replaces=(hello)\" >>pkgbuilds/other/PKGBUILD" "$C"
run_case "version regex must compile" 1 "does not compile" \
    "jq '.upstream.version_regex = \"^v([0-9]+$\"' $R/meta.json >m && mv m $R/meta.json" "$C"
run_case "bump: an unknown base fails" 1 "" "$gitinit" "$B" no-such-ref
run_case "changed: an unknown base or recipe fails" 1 "neither a commit nor a recipe" "$gitinit" "$here/bin/changed" no-such-ref
run_case "changed: a recipe name builds it" 0 '[{"name":"hello","arch":"x86_64"}]' ":" "$here/bin/changed" hello
U=$here/bin/upstream
stub='mkdir -p stub && printf "#!/bin/sh\nexit 0\n" >stub/updpkgsums && chmod +x stub/updpkgsums'
run_case "upstream bump: refuses a git source pinned by commit" 1 "pinned by commit" \
    "sed -i -e 's|\"hello-\$pkgver.tar.gz::https://example.org/hello/archive/v\$pkgver.tar.gz\"|\"git+https://example.org/hello.git#commit=$(printf 'c%.0s' {1..40})\"|' -e \"s/^sha256sums=('a*'/sha256sums=('SKIP'/\" $R/PKGBUILD; $stub" \
    env PATH="stub:$PATH" "$U" bump hello 1.3.0
# shellcheck disable=SC2016  # expanded by the inner bash
run_case "upstream bump: sets pkgver and pkgrel=1" 0 "ok: 1 recipe" \
    "sed -i 's/^pkgrel=1/pkgrel=4/' $R/PKGBUILD; $stub" \
    bash -c 'PATH=$PWD/stub:$PATH "$0" bump hello 1.3.0 && grep -qx "pkgver=1.3.0" pkgbuilds/hello/PKGBUILD && grep -qx "pkgrel=1" pkgbuilds/hello/PKGBUILD && echo "ok: 1 recipe"' "$U"
# shellcheck disable=SC2016  # expanded by the inner bash
run_case "upstream bump: an indented assignment is moved" 0 "moved" \
    "sed -i -e 's/^pkgver=/  pkgver=/' -e 's/^pkgrel=/\tpkgrel=/' $R/PKGBUILD; $stub" \
    bash -c 'PATH=$PWD/stub:$PATH "$0" bump hello 1.3.0 && grep -qx "  pkgver=1.3.0" pkgbuilds/hello/PKGBUILD && grep -qxP "\tpkgrel=1" pkgbuilds/hello/PKGBUILD && echo moved' "$U"
run_case "upstream bump: an assignment it cannot move fails" 1 "is not 1.3.0" \
    "sed -i 's/^pkgver=1.2.3/pkgver=\"1.2.3\" # quoted/' $R/PKGBUILD; sed -i 's/^pkgver=/ pkgver=/' $R/PKGBUILD; $stub" \
    env PATH="stub:$PATH" "$U" bump hello 1.3.0
got=$(bash -c 'source "$1/lib/common.sh"; tag_version "^v([0-9.]+)$" v1.4.2; tag_version "^v([0-9.]+)$" x1.4.2; tag_version "^(release-)?([0-9.]+)$" 2.0' _ "$here")
unit "upstream: the first group of a whole-tag match is the version" "1.4.2" "$got"
got=$(bash -c 'source "$1/lib/common.sh"; duration_seconds 08h; duration_seconds 2d' _ "$here")
unit "upstream: min_release_age is decimal (08h)" $'28800\n172800' "$got"
if ((EUID != 0)); then
    got=$(bash -c 'source "$1/lib/common.sh"; in_arch_container && echo yes || echo no' _ "$here")
    unit "a non-root shell is never a build container" "no" "$got"
fi
got=$(sed -n '/^in_arch_container()/,/^}/p' "$here/lib/common.sh" | grep -c 'PKGS_\|\$[{]*[A-Z_]*MARKER' || true)
unit "the container check cannot be redirected by the environment" "0" "$got"
got=$(sed -n '/^in_arch_container()/,/^}/p' "$here/lib/common.sh" | grep -c '/.dockerenv\|/run/.containerenv')
unit "the container check needs a container marker" "1" "$got"
# Git tags are dated by their commit, so min_release_age holds for them too.
up=$tmp/upstream-git && mkdir -p "$up" && (
    cd "$up" && g() { git -c user.name=t -c user.email=t@t "$@"; } && git init -q &&
        GIT_COMMITTER_DATE="2020-01-01T00:00:00Z" g commit -q --allow-empty -m old &&
        GIT_COMMITTER_DATE="2020-01-01T00:00:00Z" g tag -a -m 1.3.0 v1.3.0 &&
        g tag -a -m 1.4.0 v1.4.0 &&
        g tag v1.5.0
)
# v1.3.0: annotated, tagged long ago -> proposed. v1.4.0: annotated today
# on an old commit -> waits (the tag's date counts, not the commit's).
# v1.5.0: lightweight, no date of its own -> never proposed by itself.
run_case "upstream check: a git tag counts from its own date" 0 "hello 1.2.3 1.3.0" \
    "jq --arg u 'file://$up' '.upstream = {type: \"git-tag\", url: \$u, version_regex: \"^v([0-9.]+)\$\", min_release_age: \"24h\"}' $R/meta.json >m && mv m $R/meta.json" \
    "$here/bin/upstream" check
if command -v bsdtar >/dev/null; then
    run_case "package: a sticky world-writable file is refused" 1 "writable by everyone" \
        "$mkpkg && chmod 1777 p/usr/bin/hello && $tarit" "$P" hello.pkg.tar.zst
fi
rc=$tmp/repro && mkdir -p "$rc/a" "$rc/b" && echo x >"$rc/a/one.pkg.tar.zst" && cp "$rc/a/one.pkg.tar.zst" "$rc/b/" && echo y >"$rc/b/extra.pkg.tar.zst"
st=0; out=$("$here/bin/repro-compare" "$rc/a" "$rc/b" 2>&1) || st=$?
unit "repro: a package only the second build made is a difference" "1 yes" "$st $([[ $out == *extra.pkg.tar.zst* ]] && echo yes)"

# Review round 2 (CodeRabbit on #1).
# The run: script (a "run: |" block) of the workflow step with this name.
wf_step() {
    awk -v want="$2" '
        run && /^[[:space:]]*$/ { print ""; next }
        run { match($0, /^ */); if (RLENGTH < ind) exit; print substr($0, ind + 1); next }
        !found && /^ *- name: / { n = $0; sub(/^ *- name: /, "", n); found = (n == want); next }
        found && /^ *run: [|]$/ { run = 1; getline; match($0, /^ */); ind = RLENGTH; print substr($0, ind + 1) }
    ' "$1"
}
# A stub command that logs its arguments to $STUBLOG and exits with $2.
# shellcheck disable=SC2016  # the stubs expand their own arguments
stub_cmd() { printf '#!/bin/sh\necho "%s $*" >>"$STUBLOG"\nexit %s\n' "$1" "${2:-0}" >"$3/$1" && chmod +x "$3/$1"; }
# Upstream: whatever way a bump ends, the recipe goes back to root.
uw=$tmp/upstream-wf && mkdir -p "$uw/stub" "$uw/repo/bin" "$uw/repo/pkgbuilds/hello"
for c in useradd chown pkill; do stub_cmd "$c" 0 "$uw/stub"; done
# shellcheck disable=SC2016  # the stubs expand their own arguments
{
printf '#!/bin/sh\necho "git $*" >>"$STUBLOG"\ncase "$1" in ls-remote) exit 2;; esac\nexit 0\n' >"$uw/stub/git"
printf '#!/bin/sh\ncase "$*" in "pr list"*) echo 0;; esac\nexit 0\n' >"$uw/stub/gh"
printf '#!/bin/sh\nwhile [ "$1" != -- ]; do shift; done; shift; exec "$@"\n' >"$uw/stub/runuser"
printf '#!/bin/sh\ncase "$1" in check) echo "hello 1.2.3 1.3.0";; bump) echo "updpkgsums failed" >&2; exit 1;; esac\n' >"$uw/repo/bin/upstream"
echo '{"auto_merge": false}' >"$uw/repo/pkgbuilds/hello/meta.json"
}
chmod +x "$uw"/stub/* "$uw/repo/bin/upstream"
wf_step "$here/.github/workflows/upstream.yml" "One pull request per package" >"$uw/step.sh"
st=0; (cd "$uw/repo" && STUBLOG=$uw/log PATH="$uw/stub:$PATH" bash -e "$uw/step.sh" >/dev/null 2>&1) || st=$?
unit "upstream workflow: a failed bump hands the recipe back to root" "1 chown -R root: pkgbuilds/hello" \
    "$st $(grep '^chown ' "$uw/log" | tail -n1)"

# bin/publish against a release kept in a directory (tests/stubs/publish).
if command -v bsdtar >/dev/null; then
    pw=$tmp/publish
    # pkg NAME VERSION: a package file in $pw/in, printed.
    pkg() {
        local d=$pw/in/$1-$2 f=$pw/in/$1-$2-x86_64.pkg.tar.zst
        mkdir -p "$d" && printf 'pkgname = %s\npkgver = %s\n' "$1" "$2" >"$d/.PKGINFO"
        bsdtar -cf "$f" --zstd -C "$d" .PKGINFO && echo "$f"
    }
    # pub RELEASE FILE...: bin/publish testing, its status and output.
    pub() {
        local rel=$1
        shift
        REL=$rel KEY_FPR=$(printf 'A%.0s' {1..40}) PATH="$here/tests/stubs/publish:$PATH" \
            "$here/bin/publish" testing "$@" 2>&1
    }
    # tree_sums DIR: every file's name and checksum (the test container has no diff).
    tree_sums() { (cd "$1" && sha256sum -- * | sort); }
    # names RELEASE: the package names its database holds.
    names() { tar -xzOf "$1/simurvan-pkgs.db.tar.gz" --wildcards '*/desc' | sed -n '/^%NAME%$/{n;p}' | sort | xargs; }
    mkdir -p "$pw/in"
    a=$(pkg alpha 1.0-1) b=$(pkg beta 1.0-1)

    # The publish job's container has no diffutils (no cmp, no diff).
    unit "publish: compares bytes without diffutils" "0" "$(grep -cwE 'cmp|diff' "$here/bin/publish")"

    # The database and its signature went up, the log did not: a retry
    # writes the log, and a second retry does not write it twice.
    rel=$pw/log-repair
    st=0; GH_FAIL_UPLOAD=publish-log.tsv pub "$rel" "$a" >/dev/null || st=$?
    st2=0; pub "$rel" "$a" >/dev/null || st2=$?
    pub "$rel" "$a" >/dev/null || st2=$?
    unit "publish: a retry writes a log the first publish could not upload" "1 0 1" \
        "$st $st2 $(grep -c "alpha-1.0-1-x86_64.pkg.tar.zst" "$rel/publish-log.tsv" 2>/dev/null)"

    # Only the fixed-name database is there: it is what the channel has.
    rel=$pw/fixed-name
    pub "$rel" "$a" >/dev/null
    rm "$rel/simurvan-pkgs.db.tar.gz" "$rel/simurvan-pkgs.db.tar.gz.sig"
    st=0; pub "$rel" "$b" >/dev/null || st=$?
    unit "publish: the database is read from its fixed name when the .tar.gz is gone" "0 alpha beta" \
        "$st $(names "$rel")"

    # The two names of the database disagree: nothing is published.
    rel=$pw/disagree
    pub "$rel" "$a" >/dev/null
    cp -a "$rel" "$pw/disagree-before"
    printf 'other\n' >"$rel/simurvan-pkgs.db" && printf 'sig %s\n' "$(sha256sum <"$rel/simurvan-pkgs.db" | cut -d' ' -f1)" >"$rel/simurvan-pkgs.db.sig"
    cp -a "$rel/simurvan-pkgs.db" "$rel/simurvan-pkgs.db.sig" "$pw/disagree-before/"
    st=0; out=$(pub "$rel" "$b") || st=$?
    unit "publish: a channel whose two database names disagree is refused, unchanged" "1 refused unchanged" \
        "$st $([[ $out == *"do not match"* ]] && echo refused) $([[ $(tree_sums "$rel") == "$(tree_sums "$pw/disagree-before")" ]] && echo unchanged)"
fi

# Promote: the set fetched before the install test is what is published.
if command -v bsdtar >/dev/null; then
    V=$here/bin/promote-verify
    fetched='mkdir -p promote/p && printf "pkgname = hello\npkgver = 1.0-1\n" >promote/p/.PKGINFO && bsdtar -cf promote/hello-1.0-1-x86_64.pkg.tar.zst --zstd -C promote/p .PKGINFO && rm -r promote/p && echo sig >promote/hello-1.0-1-x86_64.pkg.tar.zst.sig && (cd promote && sha256sum hello-1.0-1-x86_64.pkg.tar.zst hello-1.0-1-x86_64.pkg.tar.zst.sig >hello.sha256)'
    run_case "promote: the fetched set passes" 0 "promote/hello-1.0-1-x86_64.pkg.tar.zst" "$fetched" "$V" promote hello
    run_case "promote: a package added after the fetch is refused" 1 "was not fetched" \
        "$fetched && cp promote/hello-1.0-1-x86_64.pkg.tar.zst promote/evil-1.0-1-x86_64.pkg.tar.zst" "$V" promote hello
    run_case "promote: changed bytes are refused" 1 "checksum" \
        "$fetched && echo x >>promote/hello-1.0-1-x86_64.pkg.tar.zst" "$V" promote hello
    run_case "promote: a name with no manifest is refused" 1 "no manifest" "$fetched" "$V" promote hello other
    run_case "promote: a manifest of another package is refused" 1 "is not hello" \
        "$fetched && mkdir -p q && printf 'pkgname = other\npkgver = 1.0-1\n' >q/.PKGINFO && bsdtar -cf promote/hello-1.0-1-x86_64.pkg.tar.zst --zstd -C q .PKGINFO && (cd promote && sha256sum hello-1.0-1-x86_64.pkg.tar.zst hello-1.0-1-x86_64.pkg.tar.zst.sig >hello.sha256)" \
        "$V" promote hello
fi
pf=$here/.github/workflows/promote.yml
up=$(grep -n 'actions/upload-artifact' "$pf" | cut -d: -f1 | head -n1)
it=$(grep -n 'bin/install-test' "$pf" | cut -d: -f1 | head -n1)
unit "promote workflow: the fetched files are uploaded before the install test runs" "yes" "$( ((up < it)) && echo yes)"
# shellcheck disable=SC2016  # a literal string in the workflow
unit "promote workflow: the publish job publishes only the verified set" "1" "$(grep -cF 'bin/promote-verify promote "${names[@]}"' "$pf")"

# The workflows build in the image data/build.conf names.
image=$(sed -n 's/^IMAGE=//p' "$here/data/build.conf")
for wf in "$here"/.github/workflows/*.yml; do
    while read -r used; do
        if [[ $used == "$image" ]]; then
            pass=$((pass + 1)); printf 'ok   %s uses the pinned image\n' "${wf##*/}"
        else
            failed=$((failed + 1)); printf 'FAIL %s uses %s, not data/build.conf IMAGE\n' "${wf##*/}" "$used"
        fi
    done < <(grep -oE 'archlinux:[^ "]+' "$wf" || true)
done

# Review round 3 (Greptile on #1 and #2).
if command -v bsdtar >/dev/null; then
    # A retried older publish never moves the channel back: alpha 1.0 was
    # uploaded, 2.0 published after it, then the 1.0 run is run again.
    rel=$pw/no-back
    a2=$(pkg alpha 2.0-1)
    pub "$rel" "$a" >/dev/null
    pub "$rel" "$a2" >/dev/null
    st=0; pub "$rel" "$a" >/dev/null || st=$?
    ver=$(tar -xzOf "$rel/simurvan-pkgs.db.tar.gz" --wildcards '*/desc' | sed -n '/^%VERSION%$/{n;p}' | xargs)
    unit "publish: a retried older publish is skipped and the channel keeps the newer version" "0 2.0-1" "$st $ver"
    # ...while a retry of the version the channel has still passes.
    st=0; pub "$rel" "$a2" >/dev/null || st=$?
    unit "publish: a retry of the channel's own version still passes" "0" "$st"

    # Payload paths written with a leading ./ are checked like any other.
    run_case "package: ./usr/local refused" 1 "must not install to" \
        "$mkpkg && mkdir -p p/usr/local && : >p/usr/local/x && bsdtar --uid 0 --gid 0 --uname root --gname root -cf hello.pkg.tar.zst --zstd -C p .PKGINFO .BUILDINFO .MTREE ./usr" \
        "$P" hello.pkg.tar.zst
fi
# is_elf knows a real ELF file (every program and library gets ldd -r).
elf=$(command -v bash)
got=$(PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; is_elf "$2" && echo elf || echo not' _ "$here" "$elf")
unit "is_elf: a real ELF program is an ELF file" "elf" "$got"
got=$(PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; is_elf "$2" && echo elf || echo not' _ "$here" "$here/README.md")
unit "is_elf: a text file is not" "not" "$got"
# The install test refuses a provides= or replaces= on a name the snapshot
# carries (gnupg, bash, ...), not only the reserved list.
sc=$tmp/claims && mkdir -p "$sc/stub"
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\nfor a; do n=$a; done\ncase "$n" in gnupg|bash) echo "core/$n"; exit 0;; esac\nexit 1\n' >"$sc/stub/pacman" && chmod +x "$sc/stub/pacman"
pkginfo=$'pkgname = hello\nprovides = hello-cli\nreplaces = gnupg\nprovides = bash>=5'
got=$(PATH="$sc/stub:$PATH" PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; snapshot_claims <<<"$2"' _ "$here" "$pkginfo" | xargs)
unit "install test: provides/replaces on snapshot names are found" "replaces:gnupg provides:bash" "$got"
got=$(PATH="$sc/stub:$PATH" PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; snapshot_claims <<<"$2"' _ "$here" $'pkgname = hello\nprovides = hello-cli' | xargs)
unit "install test: a name of its own is no claim" "" "$got"
unit "install test: the claims check runs on every package" "1" "$(grep -c 'snapshot_claims' "$here/bin/install-test")"
# Upstream: the unprivileged bump gets no token at all, and the checkout
# leaves none in .git/config.
uw2=$tmp/upstream-wf2 && mkdir -p "$uw2/stub" "$uw2/repo/bin" "$uw2/repo/pkgbuilds/hello"
for c in useradd chown pkill; do stub_cmd "$c" 0 "$uw2/stub"; done
# shellcheck disable=SC2016  # the stubs expand their own arguments
{
printf '#!/bin/sh\necho "git $*" >>"$STUBLOG"\ncase "$1" in ls-remote) exit 2;; esac\nexit 0\n' >"$uw2/stub/git"
printf '#!/bin/sh\ncase "$*" in "pr list"*) echo 0;; esac\nexit 0\n' >"$uw2/stub/gh"
printf '#!/bin/sh\nwhile [ "$1" != -- ]; do shift; done; shift; exec "$@"\n' >"$uw2/stub/runuser"
printf '#!/bin/sh\ncase "$1" in check) echo "hello 1.2.3 1.3.0";; bump) echo "bump-env GH=${GH_TOKEN-} GITHUB=${GITHUB_TOKEN-}" >>"%s";; esac\n' "$uw2/log" >"$uw2/repo/bin/upstream"
echo '{"auto_merge": false}' >"$uw2/repo/pkgbuilds/hello/meta.json"
}
chmod +x "$uw2"/stub/* "$uw2/repo/bin/upstream"
wf_step "$here/.github/workflows/upstream.yml" "One pull request per package" >"$uw2/step.sh"
fake=not-a-real-token
(cd "$uw2/repo" && env GH_TOKEN="$fake" GITHUB_TOKEN="$fake" STUBLOG="$uw2/log" PATH="$uw2/stub:$PATH" bash -e "$uw2/step.sh" >/dev/null 2>&1) || true
unit "upstream workflow: the bump sees no token" "bump-env GH= GITHUB=" "$(grep '^bump-env' "$uw2/log")"
uf=$here/.github/workflows/upstream.yml
unit "upstream workflow: every checkout leaves no token in .git/config" "$(grep -c 'uses: actions/checkout' "$uf")" "$(grep -c 'persist-credentials: false' "$uf")"
# SBOM: .BUILDINFO format 2 writes installed = NAME-VERSION-REL-ARCH
# (pacman's own builds do), so the name keeps every dash before the version.
if command -v bsdtar >/dev/null; then
    sb=$tmp/sbom && mkdir -p "$sb/p" "$sb/r"
    printf 'pkgname = hello\npkgver = 1.2.3-1\n' >"$sb/p/.PKGINFO"
    printf 'format = 2\nbuilddate = 1\ninstalled = python-foo-bar-1.2-1-any\ninstalled = archlinux-keyring-20261204-1-any\n' >"$sb/p/.BUILDINFO"
    bsdtar -cf "$sb/hello.pkg.tar.zst" --zstd -C "$sb/p" .PKGINFO .BUILDINFO
    good_recipe "$sb/r"
    got=$(PKGS_ROOT=$sb/r "$here/bin/sbom" --license MIT "$sb/hello.pkg.tar.zst" "$sb/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '[.packages[] | select(.SPDXID | startswith("SPDXRef-Build-")) | "\(.name) \(.versionInfo)"] | join(", ")')
    unit "sbom: build tools named from format-2 .BUILDINFO" "python-foo-bar 1.2-1, archlinux-keyring 20261204-1" "$got"
fi

# Review round 4 (CodeRabbit on #1 and #2).
# Upstream: the push's credential is in the environment, not the command
# line; whatever the bump left running is stopped; only the PKGBUILD is
# committed; auto-merge is read from main, not from what the bump wrote.
uw3=$tmp/upstream-wf3 && mkdir -p "$uw3/stub" "$uw3/repo/bin" "$uw3/repo/pkgbuilds/hello"
for c in useradd chown pkill; do stub_cmd "$c" 0 "$uw3/stub"; done
# shellcheck disable=SC2016  # the stubs expand their own arguments
{
printf '#!/bin/sh\necho "git $* cfg=${GIT_CONFIG_COUNT-}:${GIT_CONFIG_KEY_0-}" >>"$STUBLOG"\ncase "$1" in ls-remote) exit 2;; show) echo "{\\"auto_merge\\": false}";; esac\nexit 0\n' >"$uw3/stub/git"
printf '#!/bin/sh\necho "gh $*" >>"$STUBLOG"\ncase "$*" in "pr list"*) echo 0;; esac\nexit 0\n' >"$uw3/stub/gh"
printf '#!/bin/sh\nwhile [ "$1" != -- ]; do shift; done; shift; exec "$@"\n' >"$uw3/stub/runuser"
printf '#!/bin/sh\ncase "$1" in check) echo "hello 1.2.3 1.3.0";; bump) echo "{\\"auto_merge\\": true}" >pkgbuilds/hello/meta.json;; esac\n' >"$uw3/repo/bin/upstream"
echo '{"auto_merge": false}' >"$uw3/repo/pkgbuilds/hello/meta.json"
}
chmod +x "$uw3"/stub/* "$uw3/repo/bin/upstream"
wf_step "$here/.github/workflows/upstream.yml" "One pull request per package" >"$uw3/step.sh"
(cd "$uw3/repo" && env GH_TOKEN=not-real STUBLOG="$uw3/log" PATH="$uw3/stub:$PATH" bash -e "$uw3/step.sh" >/dev/null 2>&1) || true
unit "upstream workflow: the push's credential is not on its command line" "0 1" \
    "$(grep -c '^git -c http' "$uw3/log") $(grep -c '^git push -q origin upstream/hello-1.3.0 cfg=1:http.https://github.com/.extraheader' "$uw3/log")"
unit "upstream workflow: whatever the bump left running is stopped" "1" "$(grep -c '^pkill -KILL -u bump' "$uw3/log")"
unit "upstream workflow: only the PKGBUILD is committed" "git add pkgbuilds/hello/PKGBUILD" "$(grep '^git add' "$uw3/log" | sed 's/ cfg=.*//')"
unit "upstream workflow: auto-merge is read from main, not from the bump" "0" "$(grep -c '^gh pr merge' "$uw3/log")"
# Upstream check: a tag that cannot be fetched is a failed read, not a
# lightweight tag.
gw=$tmp/git-nofetch && mkdir -p "$gw"
realgit=$(command -v git)
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\nfor a; do [ "$a" = fetch ] && exit 128; done\nexec %s "$@"\n' "$realgit" >"$gw/git" && chmod +x "$gw/git"
st=0; (cd "$tmp" && root=$tmp/nofetch && mkdir -p "$root" && good_recipe "$root" &&
    jq --arg u "file://$tmp/upstream-git" '.upstream = {type: "git-tag", url: $u, version_regex: "^v([0-9.]+)$", min_release_age: "24h"}' \
        "$root/pkgbuilds/hello/meta.json" >"$root/m" && mv "$root/m" "$root/pkgbuilds/hello/meta.json" &&
    PATH="$gw:$PATH" PKGS_ROOT=$root "$here/bin/upstream" check >/dev/null 2>&1) || st=$?
unit "upstream check: a tag that cannot be fetched fails the check" "1" "$st"
# Check: local sources stay in the recipe directory; arch-specific claims
# and weak checksums are read like the plain ones.
run_case "local source outside the recipe directory refused" 1 "outside the recipe directory" \
    "echo x >pkgbuilds/shared.conf && sed -i \"s|local.conf)|../shared.conf)|\" $R/PKGBUILD && sed -i \"s|'b\\{64\\}'|'\$(sha256sum <pkgbuilds/shared.conf | cut -d' ' -f1)'|\" $R/PKGBUILD" "$C"
run_case "arch-specific replaces is part of ownership" 1 "belongs to the OS" \
    "echo \"replaces_x86_64=(pacman)\" >>$R/PKGBUILD" "$C"
run_case "arch-specific md5sums refused" 1 "too weak" \
    "printf 'source_x86_64=(\"x-\\\$pkgver.tar.gz::https://example.org/x.tar.gz\")\nsha256sums_x86_64=(%s)\nmd5sums_x86_64=(%s)\n' \"\$(printf 'c%.0s' {1..64})\" \"\$(printf 'd%.0s' {1..32})\" >>$R/PKGBUILD" "$C"
rj=$tmp/rj && good_recipe "$rj" && echo "makedepends_x86_64=(cmake)" >>"$rj/pkgbuilds/hello/PKGBUILD"
got=$(PKGS_ROOT=$rj bash -c 'source "$1/lib/common.sh"; recipe_json "$2" | jq -c .makedepends_x86_64' _ "$here" "$rj/pkgbuilds/hello")
unit "recipe_json: arch-specific dependencies are read" '["cmake"]' "$got"
unit "build: arch-specific dependencies are installed" "1" "$(grep -c 'makedepends_x86_64' "$here/bin/build")"
# check-bump: a snapshot move rebuilds every recipe, so each needs a bump.
run_case "bump: a snapshot move without bumps fails" 1 "snapshot moved" \
    "mkdir -p data && echo 'SNAPSHOT=2026/12/01' >data/build.conf && $gitinit; echo 'SNAPSHOT=2026/12/20' >data/build.conf; $commit" "$B" base
run_case "bump: a snapshot move with bumps passes" 0 "bumped hello" \
    "mkdir -p data && echo 'SNAPSHOT=2026/12/01' >data/build.conf && $gitinit; echo 'SNAPSHOT=2026/12/20' >data/build.conf; sed -i 's/^pkgrel=1/pkgrel=2/' $R/PKGBUILD; $commit" "$B" base
if command -v bsdtar >/dev/null; then
    # A release with more assets than a pipe holds is still read whole.
    rel=$pw/many
    pub "$rel" "$a" >/dev/null
    for i in $(seq 1 3000); do : >"$rel/padding-asset-number-$i.txt"; done
    st=0; pub "$rel" "$b" >/dev/null || st=$?
    unit "publish: a release with thousands of assets keeps what its database had" "0 alpha beta" "$st $(names "$rel")"
    # A file uploaded before, whose log line never went up, gets it from
    # the next publish of anything.
    rel=$pw/log-other
    GH_FAIL_UPLOAD=publish-log.tsv pub "$rel" "$a" >/dev/null || true
    pub "$rel" "$b" >/dev/null || true
    unit "publish: an earlier package's missing log line is written by the next publish" "1 1" \
        "$(grep -c alpha-1.0-1 "$rel/publish-log.tsv" 2>/dev/null) $(grep -c beta-1.0-1 "$rel/publish-log.tsv" 2>/dev/null)"
    # A signature left from an earlier try, without its package, is replaced.
    rel=$pw/stray-sig
    pub "$rel" "$a" >/dev/null
    g=$(pkg gamma 1.0-1)
    echo stale >"$rel/${g##*/}.sig"
    st=0; pub "$rel" "$g" >/dev/null || st=$?
    unit "publish: a stray signature without its package is replaced" "0 alpha gamma" "$st $(names "$rel")"
    # SBOM keeps upper-case checksums, lower-cased.
    sb2=$tmp/sbom2 && mkdir -p "$sb2/p" && good_recipe "$sb2/r"
    sed -i "s/'a\{64\}'/'$(printf 'A%.0s' {1..64})'/" "$sb2/r/pkgbuilds/hello/PKGBUILD"
    printf 'pkgname = hello\npkgver = 1.2.3-1\n' >"$sb2/p/.PKGINFO" && printf 'format = 2\nbuilddate = 1\n' >"$sb2/p/.BUILDINFO"
    bsdtar -cf "$sb2/hello.pkg.tar.zst" --zstd -C "$sb2/p" .PKGINFO .BUILDINFO
    got=$(PKGS_ROOT=$sb2/r "$here/bin/sbom" --license MIT "$sb2/hello.pkg.tar.zst" "$sb2/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '.packages[] | select(.SPDXID == "SPDXRef-Source-0") | .checksums[0].checksumValue')
    unit "sbom: an upper-case checksum is kept, lower-cased" "$(printf 'a%.0s' {1..64})" "$got"
    # SBOM: the package's declared licence is every licence its PKGBUILD
    # names (bundled parts under another licence), not only meta.json's one.
    unit "sbom: one licence is declared as it is" "MIT" "$(PKGS_ROOT=$sb2/r "$here/bin/sbom" --license MIT "$sb2/hello.pkg.tar.zst" "$sb2/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '.packages[] | select(.SPDXID == "SPDXRef-Package") | .licenseDeclared')"
    sed -i 's/^license=(MIT)$/license=(MIT CC-BY-4.0)/' "$sb2/r/pkgbuilds/hello/PKGBUILD"
    unit "sbom: every licence of the PKGBUILD is declared" "MIT AND CC-BY-4.0" "$(PKGS_ROOT=$sb2/r "$here/bin/sbom" --license MIT "$sb2/hello.pkg.tar.zst" "$sb2/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '.packages[] | select(.SPDXID == "SPDXRef-Package") | .licenseDeclared')"
    sed -i "s/^license=(MIT CC-BY-4.0)\$/license=(MIT 'Apache-2.0 OR BSD-3-Clause')/" "$sb2/r/pkgbuilds/hello/PKGBUILD"
    unit "sbom: a licence expression is grouped" "MIT AND (Apache-2.0 OR BSD-3-Clause)" "$(PKGS_ROOT=$sb2/r "$here/bin/sbom" --license MIT "$sb2/hello.pkg.tar.zst" "$sb2/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '.packages[] | select(.SPDXID == "SPDXRef-Package") | .licenseDeclared')"
    sed -i 's/^license=(.*)$/license=()/' "$sb2/r/pkgbuilds/hello/PKGBUILD"
    unit "sbom: no licence in the PKGBUILD falls back to --license" "Zlib" "$(PKGS_ROOT=$sb2/r "$here/bin/sbom" --license Zlib "$sb2/hello.pkg.tar.zst" "$sb2/r/pkgbuilds/hello" 2>/dev/null |
        jq -r '.packages[] | select(.SPDXID == "SPDXRef-Package") | .licenseDeclared')"
fi
# ldd -r: a required library that binds now and misses a symbol stops the
# program from starting, so it fails the program; a lazily bound one is a note.
lsample=$'undefined symbol: own_sym\t(/opt/x/bin/prog)\nundefined symbol: missing\t(/usr/lib/libnow.so.1)\nundefined symbol: ff_x\t(/opt/x/lib/liblazy.so.2)'
rs=$tmp/readelf && mkdir -p "$rs"
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\nfor a; do f=$a; done\ncase "$f" in */libnow.so.1) echo " 0x000000000000001e (FLAGS)              BIND_NOW";; esac\nexit 0\n' >"$rs/readelf" && chmod +x "$rs/readelf"
got=$(PATH="$rs:$PATH" PKGS_ROOT=$here bash -c 'source "$1/lib/common.sh"; ldd_fatal_undefined /opt/x/bin/prog <<<"$2"' _ "$here" "$lsample" | xargs)
unit "ldd -r: a program's own symbols and a bind-now library's count" "own_sym missing" "$got"
# shellcheck disable=SC2016  # a literal string in the script
unit "install test: programs are checked with ldd_fatal_undefined" "1" "$(grep -c 'ldd_fatal_undefined "$f"' "$here/bin/install-test")"

# Review round 5 (Greptile on #1 and #2): a retry of the same publish logs
# its own source commit, not "repaired".
if command -v bsdtar >/dev/null; then
    rel=$pw/log-commit
    GH_FAIL_UPLOAD=publish-log.tsv GITHUB_SHA=c0ffee pub "$rel" "$a" >/dev/null || true
    GITHUB_SHA=c0ffee pub "$rel" "$a" >/dev/null || true
    unit "publish: a retry logs the source commit of its own files" "c0ffee" \
        "$(awk -F'\t' '$3 ~ /^alpha-1.0-1/ {print $5}' "$rel/publish-log.tsv" 2>/dev/null | xargs)"
fi

# Review round 6 (CodeRabbit on #1 and #2).
# Main builds are serial again (one group, nothing cancelled), and a main
# push plans every recipe the testing channel does not have yet, so a
# build or publish GitHub replaced while pending is caught up by the next.
# Round 9: a run outside a pull request never waits in a shared group, so
# GitHub never replaces one (pushes and manual runs alike).
unit "build workflow: only pull requests share a group" "1" \
    "$(grep -cF "format('build-{0}', github.run_id)" "$here/.github/workflows/build.yml")"
# shellcheck disable=SC2016  # a literal string in the workflow
unit "build workflow: a main push plans what the channel lacks" "1" \
    "$(grep -c 'm=$(bin/changed --unpublished' "$here/.github/workflows/build.yml")"
up6=$tmp/unpub && good_recipe "$up6" && good_recipe "$up6" beta && good_recipe "$up6" gamma
(cd "$up6" && git init -q && git -c user.name=t -c user.email=t@t add -A && git -c user.name=t -c user.email=t@t commit -qm base)
mkdir -p "$up6/db/hello-1.2.3-1" "$up6/db/beta-1.0-1"
printf '%%NAME%%\nhello\n\n%%VERSION%%\n1.2.3-1\n' >"$up6/db/hello-1.2.3-1/desc"
printf '%%NAME%%\nbeta\n\n%%VERSION%%\n1.0-1\n' >"$up6/db/beta-1.0-1/desc"
(cd "$up6/db" && tar -czf ../channel.db.tar.gz -- *)
got=$(cd "$up6" && PKGS_ROOT=$up6 "$here/bin/changed" --unpublished channel.db.tar.gz HEAD | jq -r '[.[].name] | join(" ")' || true)
unit "changed: --unpublished adds every recipe whose version the channel lacks" "beta gamma" "$got"
got=$(cd "$up6" && PKGS_ROOT=$up6 "$here/bin/changed" --unpublished missing.db.tar.gz HEAD | jq -r '[.[].name] | join(" ")' || true)
unit "changed: --unpublished with no channel database plans every recipe (the channel lacks them all)" "beta gamma hello" "$got"
if command -v bsdtar >/dev/null; then
    # A package not above the channel is skipped, not the whole batch.
    rel=$pw/batch
    pub "$rel" "$a2" >/dev/null
    st=0; out=$(pub "$rel" "$a" "$b") || st=$?
    vers=$(tar -xzOf "$rel/simurvan-pkgs.db.tar.gz" --wildcards '*/desc' | sed -n '/^%NAME%$/{n;h};/^%VERSION%$/{n;H;x;s/\n/=/;p}' | sort | xargs)
    unit "publish: an older package is skipped and the rest of the batch is published" "0 alpha=2.0-1 beta=1.0-1 skipped" \
        "$st $vers $([[ $out == *"alpha 1.0-1 is not above"* ]] && echo skipped)"
    # The stray signature is replaced first, so a stop before the package
    # still leaves a state the retry repairs; and it verifies.
    rel=$pw/stray-sig2
    pub "$rel" "$a" >/dev/null
    g2=$(pkg gamma 1.1-1)
    echo stale >"$rel/${g2##*/}.sig"
    GH_FAIL_UPLOAD=${g2##*/} pub "$rel" "$g2" >/dev/null || true
    st=0; pub "$rel" "$g2" >/dev/null || st=$?
    unit "publish: a stray signature is replaced before its package, and the retry finishes" "0 alpha gamma ok" \
        "$st $(names "$rel") $(PATH="$here/tests/stubs/publish:$PATH" gpg --verify "$rel/${g2##*/}.sig" "$rel/${g2##*/}" && echo ok)"
fi
# check-bump: the snapshot is read the way the build reads it (bash), and
# from the same merge base as the recipe diff.
run_case "bump: a quoted snapshot that did not move needs no bump" 0 "" \
    "mkdir -p data && echo 'SNAPSHOT=2026/12/01' >data/build.conf && $gitinit; echo 'SNAPSHOT=\"2026/12/01\"' >data/build.conf; $commit" "$B" base
run_case "bump: an exported snapshot move needs bumps" 1 "snapshot moved" \
    "mkdir -p data && echo 'export SNAPSHOT=2026/12/01' >data/build.conf && $gitinit; echo 'export SNAPSHOT=2026/12/20' >data/build.conf; $commit" "$B" base
run_case "bump: a snapshot moved on the base after the fork is not this branch's move" 0 "" \
    "mkdir -p data && echo 'SNAPSHOT=2026/12/01' >data/build.conf && $gitinit && git checkout -q -b feat && git checkout -q base && echo 'SNAPSHOT=2026/12/20' >data/build.conf && $commit && git checkout -q feat && sed -i 's/\"auto_merge\": false/\"auto_merge\": true/' $R/meta.json && $commit" "$B" base
# Check: a local path that stays in the recipe directory is fine.
run_case "local source ./local.conf passes" 0 "ok:" \
    "sed -i 's|local.conf)|./local.conf)|' $R/PKGBUILD" "$C"
# ldd -r: a lazily bound library's data reference is resolved at startup,
# so it is fatal too; only a function call through the PLT waits.
lsample2=$'undefined symbol: ff_x\t(/opt/x/lib/liblazy.so.2)\nundefined symbol: missing_data\t(/opt/x/lib/libdata.so.1)'
rs2=$tmp/readelf2 && mkdir -p "$rs2"
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\nfor a; do f=$a; done\ncase "$*" in\n  -rW*liblazy*) echo "000000004018  000300000007 R_X86_64_JUMP_SLOT 0000000000000000 ff_x + 0";;\n  -rW*libdata*) echo "000000003fd8  000200000006 R_X86_64_GLOB_DAT  0000000000000000 missing_data + 0";;\nesac\nexit 0\n' >"$rs2/readelf" && chmod +x "$rs2/readelf"
# shellcheck disable=SC2016  # expanded by the inner shell
got=$(env PATH="$rs2:$PATH" PKGS_ROOT="$here" bash -c 'source "$1/lib/common.sh"; ldd_fatal_undefined /opt/x/bin/prog <<<"$2"' _ "$here" "$lsample2" | xargs)
unit "ldd -r: a lazy library's data relocation is fatal, its PLT call is not" "missing_data" "$got"

# Review round 7 (Greptile on #1 and #2): the plan never silently skips the
# catch-up. Publishing off: the push's own changes (nothing to catch up).
# Publishing on: the channel database is read, an absent channel (404)
# means every recipe, and any other download failure fails the plan.
bw=$tmp/build-plan && mkdir -p "$bw/stub" "$bw/repo/bin" "$bw/repo/data"
printf 'REPO_NAME=simurvan-pkgs\nGITHUB_REPO=simurlabs/pkgs\nRELEASE_PREFIX=pkgs-\n' >"$bw/repo/data/publish.conf"
# shellcheck disable=SC2016  # the stubs expand their own arguments
{
printf '#!/bin/sh\necho "changed $*" >>"$STUBLOG"\necho "[]"\n' >"$bw/repo/bin/changed"
printf '#!/bin/sh\nout=""\nwhile [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2;; *) shift;; esac; done\ncase "$CURL_CODE" in 200) echo db >"$out";; esac\nprintf %%s "$CURL_CODE"\n[ "$CURL_CODE" = 000 ] && exit 6\nexit 0\n' >"$bw/stub/curl"
}
chmod +x "$bw/stub/curl" "$bw/repo/bin/changed"
wf_step "$here/.github/workflows/build.yml" "What to build" >"$bw/step.sh"
plan() { # PUBLISH_ENABLED CURL_CODE -> status and the bin/changed call
    : >"$bw/log"
    local st=0
    (cd "$bw/repo" && env EVENT=push BEFORE=abc123 PUBLISH_ENABLED="$1" CURL_CODE="$2" STUBLOG="$bw/log" \
        GITHUB_OUTPUT="$bw/out" PATH="$bw/stub:$PATH" bash -e "$bw/step.sh" >/dev/null 2>&1) || st=$?
    printf '%s %s' "$st" "$(sed 's/ /_/g' "$bw/log" | xargs)"
}
unit "build plan: publishing off plans the push's own changes" "0 changed_abc123" "$(plan false 200)"
unit "build plan: publishing on reads the channel database" "0 changed_--unpublished_channel.db.tar.gz_abc123" "$(plan true 200)"
unit "build plan: no channel yet (404) plans every recipe" "0 changed_--unpublished_channel.db.tar.gz_abc123" "$(plan true 404)"
unit "build plan: a failed download fails the plan" "1 " "$(plan true 503)"

# Review round 8 (CodeRabbit on #2).
# --unpublished fails, not plans nothing, when it cannot read its inputs.
echo 'not a gzip archive' >"$up6/bad.db.tar.gz"
st=0; (cd "$up6" && PKGS_ROOT=$up6 "$here/bin/changed" --unpublished bad.db.tar.gz HEAD >/dev/null 2>&1) || st=$?
unit "changed: --unpublished fails on a channel database it cannot read" "1" "$st"
orphan=$(cd "$up6" && git -c user.name=t -c user.email=t@t commit-tree -m orphan "$(git mktree </dev/null)")
st=0; (cd "$up6" && PKGS_ROOT=$up6 "$here/bin/changed" --unpublished channel.db.tar.gz "$orphan" >/dev/null 2>&1) || st=$?
unit "changed: --unpublished fails when the push's own changes cannot be read" "1" "$st"
# makepkg finds a local source by its name at the recipe root.
run_case "nested local source refused" 1 "at the recipe root" \
    "mkdir -p $R/sub && mv $R/local.conf $R/sub/ && sed -i 's|local.conf)|sub/local.conf)|' $R/PKGBUILD" "$C"
# Only dynamic relocations count: a static PLT32 kept by --emit-relocs is
# not a startup reference.
rs3=$tmp/readelf3 && mkdir -p "$rs3"
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\ncase "$*" in\n  *-D*) echo "000000004018  000300000007 R_X86_64_JUMP_SLOT 0000000000000000 ff_x + 0";;\n  -rW*) echo "000000004018  000300000007 R_X86_64_JUMP_SLOT 0000000000000000 ff_x + 0"; echo "000000001139  000300000004 R_X86_64_PLT32 0000000000000000 ff_x - 4";;\nesac\nexit 0\n' >"$rs3/readelf" && chmod +x "$rs3/readelf"
# shellcheck disable=SC2016  # expanded by the inner shell
got=$(env PATH="$rs3:$PATH" PKGS_ROOT="$here" bash -c 'source "$1/lib/common.sh"; ldd_fatal_undefined /opt/x/bin/prog <<<"$2"' _ "$here" $'undefined symbol: ff_x\t(/opt/x/lib/liblazy.so.2)' | xargs)
unit "ldd -r: a static relocation kept by --emit-relocs is not fatal" "" "$got"

# Review round 9 (CodeRabbit on #1): a publish stopped between any two
# database uploads is finished by the next one (a file always goes up before
# its signature, the fixed name after the archive, so one verifying copy
# remains; the newer verifying copy is taken).
if command -v bsdtar >/dev/null; then
    for stop in simurvan-pkgs.db.tar.gz simurvan-pkgs.db.tar.gz.sig simurvan-pkgs.db simurvan-pkgs.db.sig \
        simurvan-pkgs.files.tar.gz simurvan-pkgs.files.tar.gz.sig simurvan-pkgs.files simurvan-pkgs.files.sig; do
        rel=$pw/stop-$stop
        pub "$rel" "$a" >/dev/null
        GH_FAIL_UPLOAD=$stop pub "$rel" "$b" >/dev/null 2>&1 || true
        st=0; pub "$rel" "$b" >/dev/null 2>&1 || st=$?
        # sha256sum, not cmp: the test container has no diffutils.
        same=no
        [[ $(sha256sum <"$rel/simurvan-pkgs.db") == "$(sha256sum <"$rel/simurvan-pkgs.db.tar.gz")" &&
            $(sha256sum <"$rel/simurvan-pkgs.files") == "$(sha256sum <"$rel/simurvan-pkgs.files.tar.gz")" ]] && same=yes
        unit "publish: stopped at $stop, the next publish finishes" "0 alpha beta yes" "$st $(names "$rel") $same"
    done
fi
# A versioned undefined symbol (ldd: "sym, version V"; readelf: sym@V).
rs4=$tmp/readelf4 && mkdir -p "$rs4"
# shellcheck disable=SC2016  # the stub expands its own arguments
printf '#!/bin/sh\ncase "$*" in\n  *-D*) echo "000000003fd8  000200000006 R_X86_64_GLOB_DAT 0000000000000000 missing_data@VERSION_1 + 0";;\nesac\nexit 0\n' >"$rs4/readelf" && chmod +x "$rs4/readelf"
# shellcheck disable=SC2016  # expanded by the inner shell
got=$(env PATH="$rs4:$PATH" PKGS_ROOT="$here" bash -c 'source "$1/lib/common.sh"; ldd_fatal_undefined /opt/x/bin/prog <<<"$2"' _ "$here" $'undefined symbol: missing_data, version VERSION_1\t(/opt/x/lib/libdata.so.1)' | xargs)
unit "ldd -r: a versioned data relocation in a lazy library is fatal" "missing_data" "$got"

# Review round 10 (Greptile on #2): the files database catches up on a
# package that is not in this publish's arguments.
if command -v bsdtar >/dev/null; then
    rel=$pw/files-lag
    pub "$rel" "$a" >/dev/null
    GH_FAIL_UPLOAD=simurvan-pkgs.files.tar.gz pub "$rel" "$b" >/dev/null 2>&1 || true
    st=0; pub "$rel" "$a" >/dev/null 2>&1 || st=$?
    fnames=$(tar -xzOf "$rel/simurvan-pkgs.files.tar.gz" --wildcards '*/desc' | sed -n '/^%NAME%$/{n;p}' | sort | xargs)
    unit "publish: the files database catches up on a package this publish does not carry" "0 alpha beta" "$st $fnames"
fi

# Review round 11 (Greptile on #2): recovery never replaces a newer
# version this publish brings, and a recovered package is logged as
# repaired, not with this run's commit.
if command -v bsdtar >/dev/null; then
    rel=$pw/files-lag-newer
    a3=$(pkg alpha 3.0-1)
    pub "$rel" "$a" >/dev/null
    GH_FAIL_UPLOAD=simurvan-pkgs.files.tar.gz pub "$rel" "$a2" >/dev/null 2>&1 || true
    st=0; pub "$rel" "$a3" >/dev/null 2>&1 || st=$?
    dv=$(tar -xzOf "$rel/simurvan-pkgs.db.tar.gz" --wildcards '*/desc' | sed -n '/^%VERSION%$/{n;p}' | xargs)
    fv=$(tar -xzOf "$rel/simurvan-pkgs.files.tar.gz" --wildcards '*/desc' | sed -n '/^%VERSION%$/{n;p}' | xargs)
    unit "publish: recovery never replaces the newer version this publish brings" "0 3.0-1 3.0-1" "$st $dv $fv"
    rel=$pw/files-lag-log
    pub "$rel" "$a" >/dev/null
    GH_FAIL_UPLOAD=simurvan-pkgs.files.tar.gz pub "$rel" "$b" >/dev/null 2>&1 || true
    GITHUB_SHA=unrelated pub "$rel" "$a" >/dev/null 2>&1 || true
    unit "publish: a recovered package is logged as repaired, not with this run's commit" "repaired" \
        "$(awk -F'\t' '$3 ~ /^beta-/ {print $5}' "$rel/publish-log.tsv" | xargs)"
fi

# GitLab releases: dated by GitLab's released_at (lightweight tags have no
# date of their own, so a git-tag watch would never propose them).
gl=$tmp/gitlab && mkdir -p "$gl/stub"
cat >"$gl/releases.json" <<'JSON'
[
  {"tag_name": "1.5.0", "released_at": "2099-01-01T00:00:00.000Z", "upcoming_release": false},
  {"tag_name": "1.4.0", "released_at": "2020-01-01T00:00:00.000Z", "upcoming_release": true},
  {"tag_name": "1.3.0", "released_at": "2020-01-01T00:00:00.000Z", "upcoming_release": false},
  {"tag_name": "nightly", "released_at": "2020-01-01T00:00:00.000Z", "upcoming_release": false}
]
JSON
printf '#!/bin/sh\necho "$*" >>"%s/urls"\ncat "%s/releases.json"\n' "$gl" "$gl" >"$gl/stub/curl" && chmod +x "$gl/stub/curl"
glmeta="jq '.upstream = {type: \"gitlab-release\", project: \"group/sub/hello\", version_regex: \"^([0-9.]+)\$\", min_release_age: \"24h\"}' $R/meta.json >m && mv m $R/meta.json"
# 1.5.0 is too new, 1.4.0 is an upcoming release, 1.3.0 is proposed.
run_case "upstream check: a GitLab release counts from its release date" 0 "hello 1.2.3 1.3.0" \
    "$glmeta" env PATH="$gl/stub:$PATH" "$here/bin/upstream" check
unit "upstream check: the GitLab project path is URL-encoded" "yes" \
    "$(grep -q 'projects/group%2Fsub%2Fhello/releases' "$gl/urls" && echo yes || echo no)"
run_case "gitlab-release passes the recipe checks" 0 "ok: 1 recipe" "$glmeta" "$C"
run_case "gitlab-release needs a project path" 1 "upstream.project must be" \
    "$glmeta && jq '.upstream.project = \"https://gitlab.com/x\"' $R/meta.json >m && mv m $R/meta.json" "$C"

# Paging: a full first page (100 releases newer than the pin), then a newer one on
# page two; and the same with page two failing, which must propose nothing
# (page one alone would otherwise yield 1.2.103).
glp=$tmp/gitlab-pages && mkdir -p "$glp/ok" "$glp/bad"
jq -n '[range(100) | {tag_name: "1.2.\(. + 4)", released_at: "2020-01-01T00:00:00.000Z", upcoming_release: false}]' >"$glp/page1.json"
echo '[{"tag_name": "1.3.0", "released_at": "2020-01-01T00:00:00.000Z", "upcoming_release": false}]' >"$glp/page2.json"
for mode in ok bad; do
    {
        printf '#!/bin/sh\ncase "$*" in\n'
        printf '  *page=1) cat "%s/page1.json" ;;\n' "$glp"
        if [ "$mode" = ok ]; then printf '  *page=2) cat "%s/page2.json" ;;\n' "$glp"; else printf '  *page=2) exit 22 ;;\n'; fi
        printf '  *) echo "[]" ;;\nesac\n'
    } >"$glp/$mode/curl"
    chmod +x "$glp/$mode/curl"
done
run_case "upstream check: a GitLab release on page two is found" 0 "hello 1.2.3 1.3.0" \
    "$glmeta" env PATH="$glp/ok:$PATH" "$here/bin/upstream" check
st=0; out=$(root=$tmp/glp-bad && mkdir -p "$root" && good_recipe "$root" && cd "$root" && eval "$glmeta" &&
    PKGS_ROOT=$root env PATH="$glp/bad:$PATH" "$here/bin/upstream" check 2>&1) || st=$?
unit "upstream check: a failed second page fails the check and proposes nothing" "1 no" \
    "$st $([[ $out == *"hello 1.2.3"* ]] && echo yes || echo no)"

# npm: versions dated by the registry's "time"; too new, deprecated,
# unpublished (in time, not in versions) and pre-release versions never count.
np=$tmp/npm && mkdir -p "$np/stub"
cat >"$np/doc.json" <<'JSON'
{
  "time": {"created": "2020-01-01T00:00:00.000Z", "modified": "2099-01-01T00:00:00.000Z",
           "1.2.3": "2020-01-01T00:00:00.000Z", "1.3.0": "2020-02-01T00:00:00.000Z",
           "1.3.1": "2020-02-15T00:00:00.000Z",
           "1.4.0": "2020-03-01T00:00:00.000Z", "1.5.0": "2020-04-01T00:00:00.000Z",
           "1.6.0-beta.1": "2020-05-01T00:00:00.000Z", "1.7.0": "2099-01-01T00:00:00.000Z"},
  "versions": {"1.2.3": {}, "1.3.0": {}, "1.3.1": {"deprecated": ""}, "1.4.0": {"deprecated": "broken"},
               "1.6.0-beta.1": {}, "1.7.0": {}}
}
JSON
printf '#!/bin/sh\necho "$*" >>"%s/urls"\ncat "%s/doc.json"\n' "$np" "$np" >"$np/stub/curl" && chmod +x "$np/stub/curl"
npmeta="jq '.upstream = {type: \"npm\", package: \"@scope/hello\", version_regex: \"^([0-9]+[.][0-9]+[.][0-9]+)\$\", min_release_age: \"24h\"}' $R/meta.json >m && mv m $R/meta.json"
# 1.7.0 is too new, 1.6.0-beta.1 a pre-release, 1.5.0 unpublished, 1.4.0
# deprecated; 1.3.1's deprecation was lifted (an empty message): 1.3.1.
run_case "upstream check: an npm version counts from its publish time" 0 "hello 1.2.3 1.3.1" \
    "$npmeta" env PATH="$np/stub:$PATH" "$here/bin/upstream" check
unit "upstream check: the npm scope's slash is encoded" "yes" \
    "$(grep -q 'registry.npmjs.org/@scope%2Fhello' "$np/urls" && echo yes || echo no)"
# A regex that would also match a pre-release's suffix still never takes it.
run_case "upstream check: an npm pre-release never counts, whatever the regex" 0 "hello 1.2.3 1.3.1" \
    "$npmeta && jq '.upstream.version_regex = \"^([0-9]+[.][0-9]+[.][0-9]+).*\$\"' $R/meta.json >m && mv m $R/meta.json" \
    env PATH="$np/stub:$PATH" "$here/bin/upstream" check
run_case "npm passes the recipe checks" 0 "ok: 1 recipe" "$npmeta" "$C"
run_case "npm needs a package name" 1 "upstream.package must be" \
    "$npmeta && jq '.upstream.package = \"https://www.npmjs.com/package/x\"' $R/meta.json >m && mv m $R/meta.json" "$C"

# No foreign OS names in the repository (words only, not file formats).
if bad=$(git -C "$here" grep -nIiE '\b(ubuntu|debian|fedora|o''marchy|cosmic|system76|manjaro|endeavour)\b' -- . ':!tests/run.sh' ':!.github/workflows/*' 2>/dev/null); then
    failed=$((failed + 1)); printf 'FAIL foreign OS names:\n%s\n' "$bad"
else
    pass=$((pass + 1)); printf 'ok   no foreign OS names\n'
fi

printf '\n%d passed, %d failed\n' "$pass" "$failed"
((failed == 0))
