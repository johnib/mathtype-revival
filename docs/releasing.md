# Releasing (maintainers)

How a new version gets to Homebrew users. User install steps: [install.md](install.md).

A release starts only from a tag. When you push a tag `v<x.y.z>`, the workflow
`.github/workflows/release.yml` does the full release. A push to `main` does not make a release.

## When to release

- Versions: `0.x.0` for new features, `0.x.y` for fixes only, until 1.0.
- Release when user-visible changes collect under `## [Unreleased]` in `CHANGELOG.md`, about
  once a week.
- Release a fix at once for a bad bug.
- Each PR with a user-visible change adds a line under `## [Unreleased]` in `CHANGELOG.md`.

## Make a release

1. Make a branch from `main`. Set `version` in `Sources/MathCore/Version.swift`. This is the
   only place that sets the version.
2. In `CHANGELOG.md`, move the `[Unreleased]` notes under a new heading
   `## [<x.y.z>] - <yyyy-mm-dd>`. Update the compare links at the end of the file.
3. Open a PR, and merge it when CI passes.
4. Tag the merge commit and push the tag:

   ```sh
   git fetch origin
   git tag v<x.y.z> <merge-sha>
   git push origin v<x.y.z>
   ```

5. Watch the run: `gh run watch $(gh run list --workflow release.yml --limit 1 --json databaseId --jq '.[0].databaseId')`.

Do not run `scripts/release.sh` by hand for a public release. Use it only for a local test build.

A tag with a pre-release suffix, for example `v0.2.0-rc.1`, makes a GitHub pre-release of the
version in `Version.swift` (here 0.2.0). It does not change the tap, so Homebrew users do not get
it.

## What the workflow does

The workflow runs on a GitHub-hosted runner (`xcode-27`) in the environment `release`. Only `v*`
tags can use this environment.

1. It checks that the tag is `v$(scripts/version.sh)` (or that version with a pre-release
   suffix), and that `CHANGELOG.md` has a `## [<x.y.z>]` section. If not, it stops.
2. It selects the signing level from the secrets (see the next section) and imports the identity
   into a temporary keychain.
3. It runs `scripts/release.sh`. The script builds the app with `mtr` inside, signs it, checks
   that `mtr --version` agrees, and writes these files:
   `build/MathTypeRevival-<x.y.z>.zip`, `build/MathTypeRevival-<x.y.z>.dSYM.zip`,
   `build/SHA256SUMS` and `build/MathTypeRevival-<x.y.z>.dSYM-UUIDS.txt`.
4. It creates the GitHub release `v<x.y.z>`. The notes are the `CHANGELOG.md` section of the
   version and the dSYM UUID lines. The assets are the zip, the dSYM zip and `SHA256SUMS`.
5. It runs `scripts/cask.sh v<x.y.z> <zip>`, which writes `version` and `sha256` into
   `Casks/mathtype-revival.rb`. It pushes this cask to `johnib/homebrew-tap` (`main`) over SSH
   with the deploy key `TAP_DEPLOY_KEY`. The commit is "mathtype-revival <x.y.z>".
6. It opens a PR in this repository with the same cask, so that the copy here stays the same
   as the tap. Merge that PR.
7. It always deletes the temporary keychain and the key files at the end.

Keep the dSYM zip of each release: without it, crash frames of that build cannot be read.

## Signing levels and secrets

Set the secrets in Settings > Environments > `release`. The workflow uses the first level that
has all its secrets. If a level has only some of its secrets, the workflow stops. This prevents
a release at a lower level by mistake.

| Level | Secrets | Result |
| --- | --- | --- |
| a) Developer ID | `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `DEVELOPER_ID`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`, `NOTARY_KEY_P8_BASE64` | Signed with the hardened runtime, notarized and stapled. A full release. |
| b) Local signing | `LOCAL_SIGNING_P12_BASE64`, `LOCAL_SIGNING_P12_PASSWORD` | Signed with "MathType Revival Local Signing". A full release. |
| c) Ad-hoc | none | An ad-hoc signature. A pre-release, with a warning that users must allow the app again. |

- `DEVELOPER_ID` is the identity name, for example `Developer ID Application: <name> (<team>)`.
- `*_P12_BASE64` is the `.p12` export of the certificate and its private key, as one base64 line:
  `base64 -i cert.p12 | pbcopy`.
- `NOTARY_KEY_*` is an App Store Connect API key (Users and Access > Integrations > Team Keys):
  its key ID, its issuer ID, and the `.p8` file as base64.
- At level a, the workflow runs `RELEASE_PUBLIC=1 DEVELOPER_ID=... NOTARY_PROFILE=mtr-notary
  scripts/release.sh`. The notary profile is in the temporary keychain (`NOTARY_KEYCHAIN`).
- Optional: the secret `MTR_HONEYCOMB_INGEST_KEY` (telemetry, #326) and the variable
  `MTR_REPORT_ENDPOINT` (Help > Report a Bug, docs/report-relay.md). Without them, the app sends
  no telemetry and keeps bug reports in its queue.
- `TAP_DEPLOY_KEY` is an SSH private key. Its public key is a deploy key with write access on
  `johnib/homebrew-tap`.

To use the same local identity as your Mac at level b, export "MathType Revival Local Signing"
from Keychain Access as a `.p12`. Then users keep their Gatekeeper and Accessibility approval
after `brew upgrade`.

## Check the result

1. `gh run view --log-failed` shows the cause if the run fails. After a fix, delete the tag
   (`git push origin :refs/tags/v<x.y.z>` and `git tag -d v<x.y.z>`), then tag again. A rerun of
   the same run replaces the release assets and the notes.
2. `gh release view v<x.y.z>` shows the three assets and the pre-release flag.
3. `gh api repos/johnib/homebrew-tap/commits/main --jq .commit.message` shows
   "mathtype-revival <x.y.z>".
4. Merge the PR "chore: cask for mathtype-revival <x.y.z>" in this repository.
5. On a Mac: `brew update && brew upgrade --cask mathtype-revival`, then `mtr --version`.

## How users get the update

Homebrew updates the taps at most once in 24 hours, before a `brew upgrade` or a `brew install`.
After that, `brew upgrade` installs the new version. A user can run `brew update` to get it
at once. `brew livecheck --cask johnib/tap/mathtype-revival` reads the latest full GitHub release
(not a pre-release).

## Install counts from release downloads (#330)

`scripts/release-stats.sh` reads `download_count` of each asset of each release with `gh api`
and builds one OTLP/HTTP JSON log record `mtr.release.downloads` for each asset (attributes
`mtr.release.tag`, `mtr.release.asset_name`, `mtr.release.asset_kind` `app_zip` / `dsym` /
`checksums` / `other`, `mtr.release.download_count`). `mtr` ships inside the app zip, so the
`app_zip` count is its count too. Without `--send` it only prints the records. With `--send` it
posts them to `$OTEL_EXPORTER_OTLP_ENDPOINT/v1/logs` (default Honeycomb) with
`HONEYCOMB_INGEST_KEY`, and needs `MTR_TELEMETRY_DATASET`, which waits for the product name
(#274) and the Honeycomb environment (#307). A weekly workflow, the semantic layer entries and
the "Usage" board chart come with #307 and #329. `scripts/tests/release-stats-test.sh` checks it
with a fixture and a stubbed `curl`.

## Read a crash or hang report (#325)

`scripts/symbolicate.sh <frames> <dsym>` turns frames of a release build into function, file
and line. `<frames>` is a MetricKit diagnostic payload, a Honeycomb event or a saved payload with
`mtr.stack.top_frames` (frames as `<image>+0x<offset>`), or a text file with one frame per line.
`<dsym>` is the release tag (it downloads the dSYM zip with `gh`), the dSYM zip, or a `.dSYM`:

```sh
scripts/symbolicate.sh crash.json v0.2.0
```

A frame whose binary UUID is not the dSYM's says "UUID mismatch": the dSYM is from another
build. `scripts/tests/symbolicate-test.sh` checks the script against a release-built fixture.
