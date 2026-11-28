# callssh-pkgs

The signed pacman repository of callssh OS. Packages only: CI in the
callssh OS repository builds, signs and publishes them here as GitHub
release assets, one release per channel (`testing`, then `stable` after a
week in testing). Do not upload by hand.

```ini
[callssh]
SigLevel = Required DatabaseRequired
Server = https://github.com/itscallssh/callssh-pkgs/releases/download/testing
```

Signing key: `FEC6E0257688FDFC46736FAA83138652895DEFF6`
(callssh OS packages, ed25519, expires 2028-11-27), shipped in the
`callssh-keyring` package.
