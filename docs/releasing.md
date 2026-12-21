# Releasing (maintainers)

How a new version gets to Homebrew users. User install steps: [install.md](install.md).

## Make a release

1. Set `version` in `Sources/MathCore/Version.swift` (the only place), move the
   `[Unreleased]` notes in `CHANGELOG.md` under the new version; commit.
2. `scripts/release.sh v<version>` (stops when the tag does not agree with the version; builds
   the app with `mtr` inside, signs, checks that `mtr --version` agrees, zips to
   `build/MathTypeRevival-<version>.zip` and writes `build/SHA256SUMS`).
3. `gh release create v<version> --prerelease --target <commit> build/MathTypeRevival-<version>.zip build/SHA256SUMS`
4. `scripts/cask.sh v<version>`: writes `version`, `sha256` and `asset_id` into
   `Casks/mathtype-revival.rb` from the uploaded asset. Commit it.
5. Copy `Casks/mathtype-revival.rb` to `Casks/` in `johnib/homebrew-tap`, commit, push.
   Then `brew update && brew upgrade --cask mathtype-revival`.

## Public release (after the Developer ID, #272)

`scripts/release.sh` signs with the hardened runtime, notarizes and staples when
`DEVELOPER_ID` (the "Developer ID Application: ..." identity) and `NOTARY_PROFILE` (a
`xcrun notarytool store-credentials` profile) are set. With `RELEASE_PUBLIC=1` it stops
unless both are set, so an ad-hoc or locally signed build cannot go out by mistake:

```sh
RELEASE_PUBLIC=1 DEVELOPER_ID="Developer ID Application: <name> (<team>)" \
  NOTARY_PROFILE=<profile> scripts/release.sh v<version>
```

Then publish without `--prerelease`, so the cask's `livecheck` finds it. Not done yet:
a release workflow on `v*` tags that runs this with the secrets in a protected environment,
and updates the tap (#275).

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

## When the repository becomes public

The token is then not needed. In the cask, drop `asset_id`, `token` and `headers`, and use the
release download URL:

```ruby
url "https://github.com/johnib/mathtype-revival/releases/download/v#{version}/MathTypeRevival-#{version}.zip"
```

Make `johnib/homebrew-tap` public too, and `brew tap johnib/tap` works without the URL. The app is
still not notarized, so the Gatekeeper step stays until it is signed with a Developer ID and
notarized (the official `homebrew/cask` repository accepts only notarized apps).
