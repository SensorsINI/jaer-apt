# jAER APT publisher

Development pilot for the [jAER](https://github.com/SensorsINI/jaer) Linux desktop application. No live package feed yet. Do not add this repository to your system sources.

## Run the offline test

On Ubuntu 24.04 with apt-utils, jq, dpkg, gzip and GnuPG, run `bash pilot.sh` as a regular user. It creates an ephemeral OpenPGP signing subkey, builds three tiny packages in a temporary directory, signs repository metadata, and verifies APT selects and downloads the newest binary. It exercises retention, renewal and rejection of replaced assets, digest mismatches, prereleases and downgrades. No packages are installed, no artifacts are uploaded and no credentials are required.

## Staging contract

- `bash fetch.sh KEYRING NEW_SITE [TRUSTED_PREVIOUS_SITE]` reads the stable GitHub Latest release. Supply a reviewed public keyring and an unused output path. Use the previous trusted deployment artifact for every subsequent run. Never take the previous manifest from an unverified mirror.
- `stage.sh` checks release metadata, digest, Debian fields, embedded keyring and source template. It retains the preceding package and index hashes. Discard the entire staging directory on failure. The GitHub digest checks transport and asset consistency. Separately review the release and build provenance before authorizing signatures.
- `index.sh` builds the stable amd64 index with a 30-day expiry. Plan weekly renewal and alert on failure.
- `bash sign.sh KEYRING NEW_SITE/dists/stable` signs and verifies both forms of Release metadata. Use an isolated GnuPG home with only the signing subkey, SIGNER set to its full fingerprint and APT_SIGNING_PASSPHRASE supplied via a protected environment. Keep the primary secret key offline.

## Signing readiness

Run `bash check-public.sh` and `bash test-signer.sh` from the checkout. Compare both entries in [fingerprints.txt](public/fingerprints.txt) independently with the offline record before approving any change to the trust anchor. The public exports must match each other and the same reviewed binary keyring in the installer. Expiry within 180 days produces a warning. The check fails inside the 30-day metadata lifetime.

The required pilot runs the package staging and APT download and an isolated signing test on disposable keys. It also tests APT against a signed empty index. No test uses production credentials. The [readiness workflow](.github/workflows/signing.yml) checks the public files and reports the stable amd64 asset ID and digest daily on main or on manual dispatch. This report does not establish provenance or eligibility for enrollment. Verify the digest independently against build output.

### One approval for each stable release

The jAER maintainer approves **publish-release** once in SensorsINI/jaer. When enrollment is enabled that job checks the draft amd64 digest against the assembled installer, publishes Latest, and dispatches signing.yml on this repository's main branch with the release run ID. Scope JAER_APT_DISPATCH_TOKEN to Actions write on SensorsINI/jaer-apt alone and store it in the source publish-release environment. It authorizes dispatch only in this design. Never use it as a signing credential.

The publisher checks GitHub's recorded publish-release approval, the source repository, tag push, workflow path, successful job and digest step. It downloads only the matching stable Latest asset and verifies the bytes, package and enrollment files. The isolated signer receives only Release metadata. No separate reviewer is required for signing. Normal publisher code review still applies.

For a retry, dispatch signing.yml on main with the same **release_run** and leave **rehearse** unchecked. An arbitrary run ID or a Latest release alone cannot authorize signing. After rollout, the daily check may renew the exact deployed package set. It cannot authorize a new package.

Leave APT_RELEASE_SIGNING_ENABLED and APT_PUBLISH_ENABLED unset until rollout. The signing and Pages jobs require both switches. No public feed is deployed yet.

### Before the first signing rehearsal

1. Complete offline recovery and independently verify both fingerprints. Review workflow and script changes on a branch. Keep the primary secret and revocation certificate offline.
2. Configure the [protected environment](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) named `apt-signing` for the main branch only. Do not configure a second required reviewer. Keep branch restrictions and disallow administrator bypass. Verify protection before enabling any signing. The workflow cannot enforce the environment's remote settings.
3. Provision only a separately protected, tested signing subkey and its passphrase as environment secrets `APT_SIGNING_SUBKEY` and `APT_SIGNING_PASSPHRASE`. Never use repository-wide secrets. The importer requires a missing primary secret and exactly one matching signing secret. Both secrets are accessible to the signing step.
4. Set the repository variable `APT_SIGNING_REHEARSAL_ENABLED` to `true` only for a supervised test. Dispatch the readiness workflow from main with **rehearse** selected. Check the exact commit before dispatch. Disable the variable afterward. The job generates an empty index on a fresh runner, verifies both signature formats and discards the result. It has no publication step or Pages permissions.

### Run the publisher pilot online

The push and PR pilot runs all five suites with temporary credentials only. Run them locally with Bash on Ubuntu 24.04 with apt-utils, jq, dpkg, gzip, Python 3 and GnuPG. The feed test simulates GitHub and HTTPS locally and uses a real isolated APT client. No installation or publication occurs.

```bash
set -e
for suite in pilot.sh test-signer.sh test-approval.sh test-handoff.sh test-feed.sh; do
    bash "$suite"
done
```

### First deployment and operation

1. Complete the supervised rehearsal and configure the dispatch credential. Verify Pages uses Actions on main with HTTPS enforced for apt.jaerproject.org. Retire the information-page workflow before publishing. It also refuses to run while publishing is enabled or a live InRelease is present.
2. On the publisher, set APT_RELEASE_SIGNING_ENABLED, APT_PUBLISH_ENABLED and the temporary APT_ALLOW_BOOTSTRAP to `true`. Dispatch signing.yml on main with operation **bootstrap**, an empty release_run and rehearse unchecked. Clear APT_ALLOW_BOOTSTRAP immediately afterward. Bootstrap requires HTTP 404 for InRelease, Release and the manifest both before staging and immediately before deployment. It is never an automatic recovery path.
3. Verify HTTPS and APT against the empty feed on clean clients before turning on JAER_APT_ENABLED in the application. For each subsequent stable release confirm the automatic **release** dispatch, hosted package digest and APT candidate. Signing receives only Release. The separate Pages job has no signing secrets.
4. The daily schedule renews when 24 days or less remain on the 30-day metadata validity window. Below 14 days it emits a warning. Subscribe maintainers to Actions failures. Manual **renew** can refresh earlier. Both paths use the signed deployed manifest without consulting GitHub Latest. The release path retains the previous version and by-hash indexes. Runs queue in the same group as Pages.
5. The signed Release binds the producing workflow run and a SHA-256 inventory of every served file except Release and its signatures. Recovery downloads that main-branch run's verified-apt-site artifact, compares InRelease with the live authenticated copy and checks the entire inventory before reuse. The artifact is retained 45 days, subject to repository retention limits. Keep retention above the renewal interval. A missing or corrupt artifact stops publication. Investigate and recover the exact trusted site before retrying. Never reset a deployed feed to empty.
6. For retries use a **new dispatch** with the original release_run. Old job reruns cannot deploy. Before switching Pages the workflow checks the previous InRelease again. After deployment it compares HTTPS responses for signatures, keys, indexes and packages against the verified artifact. A failed HTTPS check reports failure after deployment and does not roll back. Inspect live state, prior artifacts and CDN caches before retrying. Publish a higher version to correct a faulty application.
