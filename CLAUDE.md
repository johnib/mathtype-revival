# CLAUDE.md

Notes for Claude and other agents that work in this repository. Write documents in ASD-STE100
Simplified Technical English: short sentences, active voice, no -ing verb forms, no contractions.

## Releases

Details: [docs/releasing.md](docs/releasing.md).

- Make a release only with a tag. The workflow `.github/workflows/release.yml` does the release.
- Never run `scripts/release.sh` by hand for a public release. Use it only for a local test build.
- Never upload release assets or push to `johnib/homebrew-tap` by hand. The workflow does this.

### When to release

- Use `0.x.0` for new features and `0.x.y` for fixes only, until 1.0.
- Release when user-visible changes collect under `## [Unreleased]`, about once a week.
- Release a fix at once for a bad bug.

### Every PR

- A PR with a user-visible change adds one line under `## [Unreleased]` in `CHANGELOG.md`.

### Steps

1. Make a branch from `main`. Set `version` in `Sources/MathCore/Version.swift`.
2. In `CHANGELOG.md`, move the `[Unreleased]` notes under `## [x.y.z] - yyyy-mm-dd`.
   Update the compare links at the end of the file.
3. Open a PR. Merge it when CI passes.
4. Tag the merge commit and push the tag:
   `git fetch origin && git tag vX.Y.Z <merge-sha> && git push origin vX.Y.Z`.
5. Watch the run: `gh run list --workflow release.yml --limit 1`, then `gh run watch <run-id>`.
6. Check the release: `gh release view vX.Y.Z` must show the zip, the dSYM zip and `SHA256SUMS`.
7. Check the tap: `gh api repos/johnib/homebrew-tap/commits/main --jq .commit.message` must
   show "mathtype-revival X.Y.Z".
8. Merge the PR "chore: cask for mathtype-revival X.Y.Z" that the workflow opens.

The workflow stops when the tag does not agree with `Version.swift`, or when `CHANGELOG.md` has
no `## [X.Y.Z]` section. Fix the cause, delete the tag, and tag again.
