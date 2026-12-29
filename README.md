# Simurvan packages

Package recipes for Simurvan. CI builds each recipe in a clean container,
tests what it built, and (once publishing is set up) signs it into a pacman
repository. Nothing here is uploaded by hand.

```
pkgbuilds/<name>/PKGBUILD    one package per directory, named the same
pkgbuilds/<name>/meta.json   licence, upstream watch, release settings
keys/pgp/<FINGERPRINT>.asc   upstream signing keys (builds never use a keyserver)
bin/                         the tools CI runs; each says what it does with --help or in its header
data/                        build image and snapshot, allowed licences, reserved names, templates
docs/                        recipes.md (writing one), publishing.md (turning publishing on)
```

## What every package goes through

1. **Recipe checks** (`bin/check`): one package per directory; every
   source https and pinned by checksum, or a git commit; upstream keys
   vendored; a redistributable SPDX licence with a link to its text; no
   recipe may be, provide or replace a name that belongs to the OS (the
   keyring above all).
2. **Build** (`bin/build`): a clean Arch container on the same snapshot
   day the OS installs from. Files are root-owned, nothing setuid,
   nothing world-writable (`bin/check-package`). The `.BUILDINFO` and an
   SPDX SBOM are kept with each package.
3. **Reproducibility**: every package is built twice and compared; the
   report is in the run summary. A recipe marked `"reproducible": true`
   fails when the two differ.
4. **Install test** (`bin/install-test`): a fresh container installs the
   package from the snapshot, then `pacman -Qkk`, `ldd -r` on every ELF
   file, an optional smoke command, and a namcap report.
5. **Publish** (gated, `docs/publishing.md`): signed, testing first; a
   channel only moves forward and a published file never changes.

An upstream watcher opens one pull request per new release, only once the
release is at least a day old (`min_release_age`).

## Quick start

```sh
bin/add-package --kind appimage foo   # or source, archive
$EDITOR pkgbuilds/foo/PKGBUILD pkgbuilds/foo/meta.json
bin/check foo
bin/build --twice foo                 # uses docker or podman
```
