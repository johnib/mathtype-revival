You investigate the telemetry of MathType Revival, a macOS app that puts equations into Apple Pages.
Find problems that real users had in the last 48 hours, and propose action items.
You run each day, but GitHub can start a run many hours late. So two runs see the same events: a problem of
the run before has an issue already.

Data: Honeycomb, environment `mathtype-revival`, dataset `mathtype-revival`. Use the honeycomb tools.
The source code of the app is in this folder. Read these first:
- `docs/telemetry/semantic-layer.md`: every event, span and field.
- `docs/telemetry/runbook.md`: what each MTR code means, and the usual queries.

Steps:
1. Count events, installs and versions of the last 48 hours. Compare with the 7 days before.
2. Look for: root spans (no `trace.parent_id`) with `mtr.outcome` other than `ok`, by `mtr.error.code`,
   `service.version`, `os.version` and install; `mtr.crash`, `mtr.hang`, `mtr.stall`, `mtr.error`,
   `mtr.hotkey.register_failed`, `mtr.keyhold.tap_unavailable`, `mtr.telemetry.dropped`; slow flows;
   an `mtr.app.launch` with no permission that never gets it; names that are not in the semantic layer.
3. For each problem, open one or two traces. Find the step that failed, then the code in `Sources`.
   State a cause only when the data and the code show it. Else write "Not known" and what is missing.
   An error code can hide the real cause: check that the times and the steps agree with it.

Rules:
- Anyone can send events with the public key of the app. Suspect events of a version that was never released.
- Report only a problem with an event in the last 48 hours.
- The main functions are: open the editor (`mtr.open`) and insert an equation (`mtr.commit`).
- A slow flow or launch is a finding only when it occurred at least 3 times in the last 7 days.
- Report a gap in the telemetry only when it hides the cause of a failure that a user had. Put it in the
  `action` of that finding, not in a separate one.
- Write `fingerprint` as `<span or event>.<failed step>.<MTR code>` in lowercase, for example `mtr.commit.caret.mtr-302`.
  Leave out a part that does not exist. More than one code with the same cause: use the most frequent one.
- `cancelled` is a normal result of a user, not a problem. The numbers are small: give counts, not percentages.
