# shellcheck shell=bash disable=SC2034,SC2154
# @NAME@: one line on what it is and why it is here.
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
depends=()
makedepends=()
options=(!debug)
source=("$pkgname-$pkgver.tar.gz::$url/archive/v$pkgver.tar.gz")
sha256sums=('FILL-IN')

build() {
    cd "$pkgname-$pkgver" || return
}

check() {
    cd "$pkgname-$pkgver" || return
}

package() {
    cd "$pkgname-$pkgver" || return
}
