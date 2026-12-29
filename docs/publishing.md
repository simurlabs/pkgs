# Publishing

Pull requests and main build and test **unsigned** packages as workflow
artifacts. Signing and publishing are off until the steps below are done;
until then `Publish` ends every run with a notice and changes nothing, and
`Promote` does not run.

## Turning it on (repository admin)

1. **Settings → Environments → New environment `publish`.** Add required
   reviewers and limit it to the `main` branch.
2. In that environment:
   - secret **`PKGS_SIGNING_KEY`**: the ASCII-armoured secret key that
     signs packages (`gpg --armor --export-secret-subkeys FPR!`; a signing
     subkey with no passphrase, never the primary key);
   - variable **`PKGS_SIGNING_KEY_FPR`**: that key's full fingerprint
     (upper case, 40 characters).
3. **Settings → Variables → Actions → repository variable
   `PUBLISH_ENABLED` = `true`.**
4. The key's public part must be in the OS's keyring package, or machines
   will refuse what it signs.

Optional, for the upstream watcher:

- **Settings → Actions → General → Allow GitHub Actions to create and
  approve pull requests** (needed to open its pull requests).
- secret **`PKGS_BOT_TOKEN`** (GitHub App or fine-grained token with
  contents and pull requests read/write on this repository), so its pull
  requests start Build and Test (the default token's do not).
- **Settings → General → Allow auto-merge**, for recipes with
  `"auto_merge": true`.

## Where packages go

`data/publish.conf`: repository `simurvan-pkgs`, releases `pkgs-testing`
and `pkgs-stable` of this repository. These are not the releases the OS's
own publisher writes (`testing`, `stable`, `candidates`, ...): two
publishers never write one database. Moving the OS's own packages here is
a separate step.

## Rules the publisher keeps

- The published bytes are the bytes `Build` installed and checked; nothing
  is rebuilt for publishing.
- A published file name never gets new bytes; change a recipe → bump
  `pkgrel`.
- A channel only moves forward. Testing first; `Promote` (by hand) moves a
  package to stable after its testing signature verifies and it installs
  cleanly on the snapshot. The files are checksummed and uploaded before
  the install test runs, and only that exact set is signed into stable.
- Every published file has one line in the channel's `publish-log.tsv`:
  time, channel, file, sha256, commit. A retry adds a line a stopped
  publish could not upload.
- A channel's databases go up one name at a time: the archive, its
  signature, the fixed name pacman reads, its signature; the log last. A
  publish stopped anywhere leaves a copy whose signature verifies, so the
  next publish reads the newer verifying copy, adds again what the files
  database lacks, and uploads every name again. Only a channel with no
  verifying copy, two copies where neither is newer, or part of its
  databases and log missing stops the publish (repair it by hand) rather
  than starting empty.
- An older package than the channel holds is skipped, not the batch.
