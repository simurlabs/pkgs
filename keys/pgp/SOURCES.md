# Where each vendored key came from

A key here is a trust anchor: a recipe's signature check is only as good as
the key file. Each one is taken from the upstream's own publication, and its
fingerprint is checked there (not only in the pull request that adds it)
before merging. Record each key below when it is added or refreshed.

| Fingerprint | Upstream | Fetched from | Also published at |
| --- | --- | --- | --- |
| 10A714FCA3C829A605E686A5C479D18E038EAF42 | Brave (GitHub checksums, release channel) | https://brave-browser-downloads.s3.brave.com/keys/github-checksums-release.asc | https://brave.com/signing-keys/ |
| 7FE68A2E3754FA350A45F0AB68E5C22615F0E249 | Brave (GitHub checksums, release channel) | https://brave-browser-downloads.s3.brave.com/keys/github-checksums-release.asc | https://brave.com/signing-keys/ |
| B840107020F8BED83CF7696DEDC0814C91A8144D | Brave (GitHub checksums, release channel) | https://brave-browser-downloads.s3.brave.com/keys/github-checksums-release.asc | https://brave.com/signing-keys/ |
| BE677C1989D35EAB2C5F26C9351601AD01D6378E | Helium | https://github.com/imputnet/helium-linux/blob/0.23.4.1/pubkey.asc | the fingerprint in the "Signature" section of https://github.com/imputnet/helium-linux/blob/0.23.4.1/README.md |
| EF6E286DDA85EA2A4BA7DE684E2C6E8793298290 | Tor Browser Developers (signs Mullvad Browser releases) | the Tor Project's WKD: https://openpgpkey.torproject.org/.well-known/openpgpkey/torproject.org/hu/kounek7zrdx745qydx6p59t9mqjpuhdf?l=torbrowser | the fingerprint on https://support.torproject.org/tbb/how-to-verify-signature/ and https://mullvad.net/en/help/verifying-signatures |

Each file holds the key exported minimal (`gpg --armor --export-options
export-minimal --export FINGERPRINT`); `bin/check` refuses a file that does
not hold the key its name gives, and a key no recipe names.
