# CLAUDE.md

Notes for Claude and other agents that work in this repository. Write documents in ASD-STE100
Simplified Technical English: short sentences, active voice, no -ing verb forms, no contractions.

## Speed

The app must feel instant on each Mac that it supports, not only on a new one. The slowest Mac
model in the telemetry sets the standard.

Goals: the editor opens in less than 0.3 s, and an insert takes less than 0.5 s (P50, for each Mac
model).

### Suggest a speed check often

Suggest it to the maintainer in one line at the start of a session, after each release, and when
someone says that the app is slow. Do not start it without a yes. Do not suggest it again in the
same session after a no.

### The check

1. In Honeycomb, use the environment `mathtype-revival` and the last 7 days. Use only the newest
   version (`service.version`).
2. Compare `duration_ms` (COUNT, P50, P95) by `device.model.identifier` and `name`. Start with the
   flows `mtr.open` and `mtr.commit`, then look at their steps.
   For the editor itself, use the event `mtr.editor.closed`: `mtr.editor.<key|pick|pointer|panel>_*`,
   `layout`, `draw`, `ready_ms` and the freezes. Compare windows by SUM of `slow_count` over SUM of
   `count` and by MAX of `max_ms`. A percentile of percentiles is not a true number.
   Two waits are outside a span: add `mtr.open.queue_ms` to an open, `mtr.commit.wait_ms` to a commit.
3. Look at `mtr.outcome` = `ok` and at the failed flows separately. A failed flow is often a wait
   that ran to its limit: find its cause first.
4. Leave out `mtr.alert`: its time is the time that the user reads.
5. Take the step that costs the most time on the slowest Mac model. Open some slow traces of it.
6. Say how many flows the numbers come from. With less than 20, it is a hint, not a result.

### The work on a slow step

1. Open an issue with the step, the numbers and the Mac model.
2. Find the code of the step. Look for fixed waits, polls, repeated reads of Pages and work on the
   main thread.
3. Measure before and after the change on the same Mac, with at least 20 runs each.
4. Change one thing at a time. Do not remove a check that protects the text or the clipboard of the
   user.
5. After the release, compare the new version with the old one in the telemetry. Then take the next
   slow step.

Never write an install ID, a person or a single user's data in an issue, a PR or a document. Write
the Mac model and the numbers only.

## Scheduled agents

`agents/` has Claude agents that run in GitHub Actions and file the problems that they find as issues.
How they work, and how to add one: [agents/README.md](agents/README.md). Their logs are public: never
print or upload a transcript.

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
no `## [X.Y.Z]` section or an empty one. It also stops for a full release with no signing
secrets: an ad-hoc build never reaches users.

### A failed run

- Never delete or move a release tag. A ruleset blocks it on `refs/tags/v*`.
- If the cause is outside the tagged commit, fix it, then run `gh run rerun <run-id>`.
- If the tagged commit is wrong, fix it on `main`, bump the patch version, and push a new tag.

### The signing certificate

- Level b signs with "MathType Revival Local Signing", SHA-1
  `55CA574DC094603EDECFA279965CA789D50E7574` (`LOCAL_SIGNING_SHA1` in `release.yml`).
- Never change this certificate. A change resets the Accessibility permission of every user.
- The backup is in the owner's login keychain on the maintainer Mac: the identity, and the
  generic passwords "MathType Revival signing p12 (base64)" and
  "MathType Revival signing p12 password" (account `release-signing`).
