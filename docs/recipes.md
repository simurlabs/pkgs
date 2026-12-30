# Writing a recipe

Start with `bin/add-package --kind source|appimage|archive NAME`; it writes
`pkgbuilds/NAME/PKGBUILD` and `meta.json` from `data/templates/`.

## PKGBUILD

- `pkgname` equals the directory name; one package per recipe.
- Every download is `https://` with a `sha256sums` (or `sha512sums`,
  `b2sums`) entry. git sources use `git+https://` with `#commit=<40 hex>`,
  or `#tag=` plus a checksum. No `latest`, `nightly` or branch URLs.
- Upstream PGP signatures: put the key in `keys/pgp/<FINGERPRINT>.asc`
  and the full fingerprint in `validpgpkeys`.
- Prebuilt upstream files are unpacked without running anything from
  them (`bsdtar --no-same-owner`, or `unsquashfs` for an AppImage), into
  `/opt/NAME`, with a small launcher in `/usr/bin`.
- Changing a published recipe needs a higher version: a new `pkgver`, or
  `pkgrel` + 1 for the same one (`bin/check-bump`).

## meta.json

```json
{
  "license": "GPL-3.0-only",
  "redistributable": true,
  "license_evidence": "https://github.com/OWNER/REPO/blob/TAG/LICENSE",
  "upstream": {
    "type": "github-release",
    "repo": "OWNER/REPO",
    "version_regex": "^v([0-9]+\\.[0-9]+\\.[0-9]+)$",
    "min_release_age": "24h"
  },
  "release_ring": "normal",
  "auto_merge": false,
  "rebuild_on": [],
  "reproducible": false,
  "smoke": ["NAME", "--version"],
  "ldd_ignore": [{"path": "opt/NAME/plugins/*.so", "reason": "why"}]
}
```

| key | meaning |
| --- | --- |
| `license` | SPDX id; must be in `data/licenses.txt` and in the PKGBUILD's `license` |
| `redistributable` | must be `true`. Anything else belongs to the OS's vendor lane, never here |
| `license_evidence` | https link to the upstream licence text |
| `upstream.type` | `github-release` (with `repo`), `gitlab-release` (with `project`, the GitLab path; dated by the release, so lightweight tags work), `git-tag` (with `url`; annotated tags only, as a lightweight tag has no date), `npm` (with `package`, `NAME` or `@SCOPE/NAME`; dated by the registry's publish time; pre-releases and deprecated versions never count), or `none` with a `reason` |
| `upstream.version_regex` | must match the whole tag (for `npm`, the whole version); group 1 is the version |
| `upstream.min_release_age` | how old a release must be before it is proposed (default `24h`) |
| `release_ring` | `fast` for prebuilt vendor files that are only repackaged; `normal` otherwise |
| `auto_merge` | the watcher's pull request merges itself once all checks pass |
| `rebuild_on` | package names whose update needs this one rebuilt (recorded for the watcher) |
| `reproducible` | `true` turns the double-build report into a failing check |
| `bundled_libraries` | `true` when the package's launcher puts its own library folders on the search path (AppImages); the install test's `ldd -r` then does the same |
| `smoke` | a command run as an ordinary user after installing |
| `ldd_ignore` | paths left out of the `ldd -r` check, each with a reason |

## Architectures

x86_64 (and `any`, built on x86_64) today. aarch64 builds need an Arch
Linux ARM build container on an ARM runner; until that lane exists,
`bin/check` refuses `aarch64` so no recipe claims an architecture nothing
builds.

## Moving the build snapshot

`data/build.conf`'s `SNAPSHOT` decides which Arch packages every recipe
builds against, so moving it rebuilds every recipe and may change their
bytes. A published file name never gets new bytes, so the pull request that
moves `SNAPSHOT` bumps `pkgrel` in every recipe (or `pkgver`, for one that
also updates); `bin/check-bump` refuses the move otherwise.
