# shellcheck shell=bash disable=SC2034,SC2154
# @NAME@: one line on what it is and why it is here.
#
# Repackaged from the upstream release archive of prebuilt files, unpacked
# with bsdtar --no-same-owner into /opt/@NAME@.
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
options=(!strip !debug)
_archive=$pkgname-$pkgver-linux-x86_64.tar.gz
source=("$_archive::https://FILL-IN/$_archive")
sha256sums=('FILL-IN')
noextract=("$_archive")

prepare() {
    rm -rf unpacked
    mkdir unpacked
    bsdtar --no-same-owner --no-same-permissions -xf "$_archive" -C unpacked
}

package() {
    install -d "$pkgdir/opt/$pkgname" "$pkgdir/usr/bin"
    cp -a --no-preserve=ownership unpacked/. "$pkgdir/opt/$pkgname/"
    chmod -R u+rwX,go+rX,go-w,ug-s "$pkgdir/opt/$pkgname"
}
