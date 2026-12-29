# shellcheck shell=bash disable=SC2034,SC2154
# @NAME@: one line on what it is and why it is here.
#
# Repackaged from the upstream AppImage: the image is unpacked at build
# time without running it, into /opt/@NAME@, with /usr/bin/@NAME@ starting
# its AppRun. No FUSE at run time, no self-update.
#
# Moving the pin: pkgver and the checksum together (the upstream watcher
# does both); bin/build --twice @NAME@ builds and compares.

pkgname=@NAME@
pkgver=0
pkgrel=1
pkgdesc=''
arch=(x86_64)
url=''
license=()
depends=(glibc)
makedepends=(squashfs-tools)
options=(!strip !debug)
_appimage=$pkgname-$pkgver-x86_64.AppImage
source=("$_appimage::https://FILL-IN/$_appimage")
sha256sums=('FILL-IN')
noextract=("$_appimage")

# The squashfs image starts right after the ELF runtime's section headers
# (e_shoff + e_shentsize * e_shnum); nothing from the image runs.
_unpack_appimage() {
    local img=$1 shoff shentsize shnum offset
    shoff=$(od -An -t u8 -j 40 -N 8 "$img" | tr -d ' ')
    shentsize=$(od -An -t u2 -j 58 -N 2 "$img" | tr -d ' ')
    shnum=$(od -An -t u2 -j 60 -N 2 "$img" | tr -d ' ')
    offset=$((shoff + shentsize * shnum))
    [[ $(dd if="$img" bs=1 skip="$offset" count=4 status=none) == hsqs ]] || {
        echo "$img: no squashfs image at byte $offset" >&2
        return 1
    }
    rm -rf squashfs-root
    unsquashfs -quiet -no-progress -no-xattrs -offset "$offset" -dest squashfs-root "$img" >/dev/null
}

# Install the unpacked AppDir: files into /opt, a launcher, the desktop
# file pointed at the launcher, and the icon it names.
_install_appdir() {
    local cmd=$1 desktop icon f
    install -d "$pkgdir/opt/$pkgname" "$pkgdir/usr/bin"
    cp -a --no-preserve=ownership squashfs-root/. "$pkgdir/opt/$pkgname/"
    chmod -R u+rwX,go+rX,go-w,ug-s "$pkgdir/opt/$pkgname"
    printf '#!/bin/sh\nAPPDIR=/opt/%s exec /opt/%s/AppRun "$@"\n' "$pkgname" "$pkgname" >"$pkgdir/usr/bin/$cmd"
    chmod 0755 "$pkgdir/usr/bin/$cmd"
    desktop=$(find squashfs-root -maxdepth 1 -name '*.desktop' | head -n 1)
    [[ -n $desktop ]] || return 0
    sed -E -e "s|^Exec=[^ ]+|Exec=$cmd|" -e '/^TryExec=/d' -e '/^X-AppImage-/d' "$desktop" |
        install -Dm644 /dev/stdin "$pkgdir/usr/share/applications/${desktop##*/}"
    icon=$(sed -n 's/^Icon=//p' "$desktop" | head -n 1)
    for f in "squashfs-root/$icon.svg" "squashfs-root/$icon.png"; do
        [[ -f $f ]] && install -Dm644 "$f" "$pkgdir/usr/share/pixmaps/${f##*/}" && break
    done
    rm -f "$pkgdir/opt/$pkgname/.DirIcon"
}

prepare() {
    _unpack_appimage "$_appimage"
}

package() {
    _install_appdir "$pkgname"
}
