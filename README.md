# jAER APT publisher

Development pilot for the [jAER](https://github.com/SensorsINI/jaer) Linux desktop application. No live package feed yet. Do not add this repository to your system sources.

## Run the offline test

On Ubuntu 24.04 with apt-utils, jq, dpkg, gzip and GnuPG, run `bash pilot.sh` as a regular user. It creates an ephemeral OpenPGP signing subkey, builds three tiny packages in a temporary directory, signs repository metadata, and verifies APT selects and downloads the newest binary. It exercises retention, renewal and rejection of replaced assets, digest mismatches, prereleases and downgrades. No packages are installed, no artifacts are uploaded and no credentials are required.

## Staging contract

- `bash fetch.sh KEYRING NEW_SITE [TRUSTED_PREVIOUS_SITE]` reads the stable GitHub Latest release. Supply a reviewed public keyring and an unused output path. Use the previous trusted deployment artifact for every subsequent run. Never take the previous manifest from an unverified mirror.
- `stage.sh` checks release metadata, digest, Debian fields, embedded keyring and source template. It retains the preceding package and index hashes. Discard the entire staging directory on failure. The GitHub digest checks transport and asset consistency. Separately review the release and build provenance before authorizing signatures.
- `index.sh` builds the stable amd64 index with a 30-day expiry. Plan weekly renewal and alert on failure.
- `bash sign.sh KEYRING NEW_SITE/dists/stable` signs and verifies both forms of Release metadata. Use an isolated GnuPG home with only the signing subkey, SIGNER set to its full fingerprint and APT_SIGNING_PASSPHRASE supplied via a protected environment. Keep the primary secret key offline.

The current workflow runs only the disposable test. Production signing, approval, deployment and DNS are intentionally disabled pending rollout. Never deploy test packages or keys.
