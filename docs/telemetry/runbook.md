# Telemetry runbook (#329)

How the owner goes from a report or an alert to the cause. Every name is in the
[semantic layer](semantic-layer.md). How the app sends events:
[docs/telemetry.md](../telemetry.md). The definitions for Honeycomb:
[docs/telemetry/honeycomb/](honeycomb/). The plan: issue #332.

```
 user: "Error MTR-401 · Reference 7f3a9c21"
   |                         |
   | MTR code                | Reference = first 8 hex characters
   v                         v   of the trace ID
 table (section 2)     Honeycomb: trace.trace_id starts-with 7f3a9c21
   |                         |
   +--> code place           +--> spans, steps, the error, the alert
```

## The daily agent

Each day, a scheduled Claude agent reads this data and files the new problems as issues
([agents/README.md](../../agents/README.md)).

## Before you start

- Honeycomb has two environments: `mathtype-revival` (release builds) and `mathtype-revival-dev`
  (the owner's dev builds). Each has the dataset `mathtype-revival`. Use the right one.
- Honeycomb keeps events for 60 days. A user report that is older has no trace there.
- Events arrive late. The app sends every 300 s. After a failure it retries from 60 s, up to
  6 h. A trace that you cannot find at once can come later.
- A user who turned telemetry off sends nothing. Then use the local file (section 1).
- Log records (events) are found with `event.name`. Spans are found with `name`.
- A root span is a span with no `trace.parent_id`. In a query, add the filter
  `trace.parent_id does-not-exist`.

## 1. From a reference to the trace

The alert of a failed flow ends with `Error MTR-### · Reference xxxxxxxx`. The eight characters
are the start of the trace ID of that flow.

1. In Honeycomb, open the environment and the dataset. Make a query with the calculation `COUNT` and the filter `trace.trace_id starts-with <reference>`. Set the time range to
   7 days or more.
2. Open the Traces tab and click the trace ID.
3. Read the root span (`mtr.open`, `mtr.commit`, `mtr.remove` or `mtr.native_insert`):
   `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.ax.step`, `mtr.ax.error`.
4. Read the child spans and the steps (`front`, `select`, `caret`, `paste`, `default`,
   `select_picture`, `baseline`). The step that has no `ok` outcome, or the last step, shows
   where the flow stopped. The span `mtr.alert` shows if the user saw the alert.
5. Read the resource fields of the root span: `service.version`, `os.version`,
   `mtr.pages.version`, `mtr.pages.variant`, `mtr.fast_insert`, `mtr.install.id`.
6. Look up the code in section 2.

**No trace in Honeycomb.** Check these in order:

1. The report is older than 60 days, or the build is a dev build (look in the other
   environment).
2. The user turned telemetry off (the Copy Diagnostics line `Telemetry:` says so), or the
   events did not leave the Mac yet. See section 4.
3. Ask the user for the local file. The app writes every failed flow to
   `~/Library/Logs/MathType Revival/diagnostics.jsonl` (and `diagnostics.1.jsonl`), with no
   consent needed. A span line holds the full trace ID. Search for the reference:
   `grep '"trace":"7f3a9c21' diagnostics.jsonl`. Each line shows the span, `outcome`, `ms`
   and `error`. The log line `alert shown: Error MTR-401 · Reference 7f3a9c21` shows the same
   reference.

**From the text of Copy Diagnostics.**

- `Last error:` has the MTR code of the last failure that the user saw.
- `Session ID` is `service.instance.id`. It is new at each launch, and with each new install ID. `Install ID` is
  `mtr.install.id`. Both show `none` when telemetry is off. Filter on one of them to find all
  events of that launch or that install.
- The lists `Last 20 flows` and `Last 10 errors` show time, span name, outcome, duration and
  the MTR reference. They do not show the trace ID.
- The section `Last 400 log lines` has the lines `alert shown: Error MTR-### · Reference
  xxxxxxxx`. Take the reference from there, then go to step 1.

## 2. From an MTR code to its meaning

The code is the frozen number of a `DiagCode` (`Sources/Diagnostics/DiagCode.swift`). In
Honeycomb it is `mtr.error.code` (the name) and `mtr.error.number` (the number). The
`PagesBridgeError.code` map is in `Sources/PagesBridge/PagesBridgeError.swift`. What the user
reads and does: the table in [docs/user-guide.md](../user-guide.md#if-the-app-stops-with-a-message).

The first questions are the same for every code: which `service.version`? which
`mtr.pages.version` and `mtr.pages.variant`? is `mtr.fast_insert` true? how many installs
(`COUNT_DISTINCT` of `mtr.install.id`)? The last column has the extra questions.

| Code | `mtr.error.code` | Meaning | Where the code is made | Extra first questions |
|---|---|---|---|---|
| MTR-101 | `no_accessibility_permission` | The app has no Accessibility permission. | `PagesHost.swift` (guards at the start of a flow), `PagesEquationDialog.swift`, `BaselineShifter.swift` | `mtr.ax.pages`: `not_for_pages` is a permission for other apps only (macOS 27.3), or Pages on "Ask First". Did the signature change (a new build needs the permission again)? |
| MTR-102 | `hot_key_registration` | Cmd+E does not come to the app: another app or a shortcut of macOS has it. | `AppDelegate.swift` (`hotKeyDidNotCome`: the tap saw two presses in Pages, and the hot key did not come). `LiveSystem.swift` (`RegisterEventHotKey` gave an error; macOS 27.3 gives none for a key of another app) | `mtr.os_status` on the event `mtr.hotkey.register_failed`. Is `mtr.hotkey.ok` false on `mtr.app.launch`? |
| MTR-103 | `event_tap_unavailable` | The keyboard event tap could not be made. The key hold cannot keep keys. | `Lifecycle.swift` (`tapUnavailable`) | Is the event `mtr.keyhold.tap_unavailable` there? Is the permission on? |
| MTR-104 | `event_creation` | The app could not make a keyboard event. | `KeySender.swift` | Which macOS version (`os.version`)? Is it one install or many? |
| MTR-201 | `pages_not_running` | Pages is not running. | `PagesHost.swift` | Was Pages quit during the flow (look at the step)? |
| MTR-202 | `pages_not_frontmost` | Pages did not come to the front. | `PagesHost.swift` (wait for the front) | `mtr.activation.ax_frontmost_ok` on `mtr.open`. Which app was in front? |
| MTR-203 | `no_pages_window` | Pages has no document window. | `BaselineShifter.swift` | Which `mtr.pages.variant`? |
| MTR-204 | `pages_shows_dialog` | Pages shows a dialog. Nothing was pasted. | `PagesHost.swift` (check before the paste) | Which `mtr.pages.version`? Is it one Pages version? |
| MTR-205 | `pasteboard_write` | The app could not write the clipboard. | `PagesBridgeError.swift` (the code map). No `throw` of it is in the sources now. | If it shows up, a new code path raises it: search the source. |
| MTR-206 | `no_text_caret` | Pages has no insertion point in the text. | `PagesHost.swift` | `mtr.selection.state` on `mtr.edit_again.read`; `mtr.commit.target`. |
| MTR-301 | `keys_not_handled` | Pages did not answer the keys in time. Nothing was pasted. | `PagesHost.swift` (`waitForSelection`) | The most common code. Is the p95 of the steps (`select`, `caret`, `paste`) high? Is a version or Pages version worse than the rest? |
| MTR-302 | `no_copy_answer` | Pages did not answer the copy in time. | `PagesCopy.swift`, `PagesHost.swift` | `mtr.selection.read_error`: -25211 is macOS that refuses Pages (see MTR-101). `mtr.selection.read_stage` `edit_menu` or `copy_item`: another menu language. `mtr.selection.read_max_ms` near 500: Pages is slow. Then as MTR-301. Is `mtr.fast_insert` true? |
| MTR-303 | `selection_changed` | The equation to replace is not selected, or not alone. | `PagesHost.swift` | `mtr.commit.target`, `mtr.selection.unknown`. |
| MTR-304 | `selection_not_only_equation` | The selection is not one equation in the text. | `PagesHost.swift` (read of the copy) | `mtr.selection.state` (`mixed`, `text`, `object`). A floating equation gives the same code. |
| MTR-305 | `pages_lost_front` | Another app came to the front before the paste. | `PagesHost.swift` (front check), `PagesEquationDialog.swift` | Is it one install? |
| MTR-306 | `pages_lost_front_pasted` | Another app came to the front after the paste. | Same place, with `pasted: true` | `mtr.outcome` is `result_unknown`. Read the steps of the trace. |
| MTR-307 | `clipboard_changed` | A program changed the clipboard while the app read it, or directly before a paste. | `PagesCopy.swift` | Is it one install (a clipboard manager)? |
| MTR-308 | `mouse_used` | The user used the mouse during the flow. | `PagesHost.swift`, `BaselineShifter.swift` | Before or after the paste: `mtr.commit.pasted`. When: `mtr.mouse.press_after_ms`. With `mtr.selection.read_failures`, look at MTR-302 first: the user clicked because nothing happened. |
| MTR-309 | `clipboard_not_here` | The clipboard has a copy from another device that is not here yet, or a file from it, such as a photo. | `ClipboardLoan.swift`, `EditMenu.swift` | Is `mtr.open.refused_reason` `clipboard_not_here`? |
| MTR-401 | `insert_not_confirmed` | Pages did not show the equation in time. It may not be in. | `PagesHost.swift` (`waitForSelection` after the paste) | `mtr.outcome` is `result_unknown`. Same questions as MTR-301. |
| MTR-402 | `pages_showed_dialog_during_insert` | Pages showed a dialog during the paste. | `PagesHost.swift` | As MTR-204. |
| MTR-403 | `inserted_but_not_finished` | The equation is in, but a later step failed. | `PagesHost.swift` (baseline, last step, zero-width space) | `mtr.ax.step` and `mtr.ax.error` name the failed step. `mtr.baseline.path`. |
| MTR-404 | `equation_not_found` | The app did not find the equation at the insertion point. | `PagesHost.swift` | Follows MTR-306 or MTR-401? Read the earlier trace of the same install. |
| MTR-501 | `ax_call` | An Accessibility call failed. | `AXElement.swift` | `mtr.ax.step` and `mtr.ax.error` (the `AXError` number). |
| MTR-502 | `ax_timeout` | An Accessibility wait ran out. | `AXElement.swift`, `PagesEquationDialog.swift`, `BaselineShifter.swift` | `mtr.ax.step`. Group by `mtr.pages.version`: a new Pages can move its controls. |
| MTR-503 | `ax_element_not_found` | A control of Pages was not found. | `BaselineShifter.swift`, `PagesEquationDialog.swift` | `mtr.ax.step`, `mtr.pages.ui_language` (`other` can mean a changed label), `mtr.menu_lookup.failed`. |
| MTR-504 | `value_mismatch` | A field of Pages did not take the value. | `BaselineShifter.swift` | `mtr.ax.step`, `mtr.baseline.path`. |
| MTR-601 | `unsupported_in_pages_equation` | The LaTeX has commands that a Pages equation does not support. | `PagesEquationDialog.swift` | `mtr.native.unsupported_count` on `mtr.native_insert`. |
| MTR-602 | `equation_text_not_taken` | The equation field of Pages did not take the LaTeX. | `PagesEquationDialog.swift` | Span `mtr.native.fill_text`. |
| MTR-701 | `pdf_build_failed` | The picture of the equation could not be made. | `EditorWindowController.swift` (`PictureNotMade`) | `mtr.equation.size`. Is it one install? |
| MTR-702 | `payload_decode_failed` | Reserved. No code raises it now. | `DiagCode.swift` only | If it ever shows up, a new code path uses it: search the source. |
| MTR-801 | `font_check_timeout` | The math font check ran out of time. | `AppDelegate.swift` (launch) | Log only: it has no event. Ask for Copy Diagnostics and read the log lines. |
| MTR-901 | `unknown` | The error has no code. | `Flow.swift`, `CommitAlert.swift` (fallback) | A bug in the app: an error type has no code. Find its type in the trace and the source. |

## 3. From a crash or hang to the code

The app sends a crash or hang from MetricKit on a later launch, as the event `mtr.crash` or
`mtr.hang`. It has no stack text. It has `mtr.stack.hash` (the same hash is the same crash
site), `mtr.crash.app_version` (the version that crashed) and `mtr.stack.top_frames` (up to 12
frames of our binary, as `<UUID>+0x<hex>`).

1. Query: `COUNT` with the filter `event.name in mtr.crash, mtr.hang`, grouped by
   `mtr.stack.hash` and `mtr.crash.app_version`. This is the chart "Crashes and hangs by stack
   hash" of the Health board.
2. Filter on one `mtr.stack.hash`. Open one event. Copy its JSON (raw data) into a file, for
   example `event.json`. A text file with one frame on each line works too.
3. Run the script with the tag of the version that crashed (`mtr.crash.app_version`). The
   script downloads the dSYM zip of the release with `gh`:

   ```sh
   scripts/symbolicate.sh event.json v0.2.0
   ```

   It needs `jq`, `atos`, `dwarfdump`, `otool` and `gh`. For a local build, give the `.dSYM`
   instead of the tag.
4. Read the lines: function, file and line. A frame that says `UUID mismatch` came from
   another build than the dSYM. Take the dSYM of the right tag. A frame of a system library
   shows as it is.
5. When `mtr.stack.top_frames` is an empty array, no frame was in our binary. The hash then
   says only that the crash had no frame of ours. Look at `mtr.crash.signal`,
   `mtr.crash.exception_type` and the stalls of the same install.
6. For a hang, read `mtr.hang.ms`. The event `mtr.stall` (with `mtr.stall.phase`) tells which
   flow step was running during a stall of more than 1 s.

More on the script: [docs/releasing.md](../releasing.md#read-a-crash-or-hang-report-325).

## 4. No events come

```
 app --(gate open?)--> queue --(key ok?)--> Honeycomb --(plan ok?)--> dataset
```

Check from the left to the right.

1. **Environment.** A dev build sends to `mathtype-revival-dev`, a release build to
   `mathtype-revival`. Look at `deployment.environment.name` and the other environment.
2. **Time.** The app sends every 300 s, at 100 items, at a wake and at quit. After a failure
   it waits from 60 s up to 6 h. Wait, then look again.
3. **The gate.** The Copy Diagnostics line `Telemetry:` says why the app sends nothing. The
   reasons: the user turned telemetry off, `MTRTelemetryDisabled`, `DO_NOT_TRACK=1`,
   `OTEL_SDK_DISABLED=true`, or no key in the build. A custom `OTEL_EXPORTER_OTLP_ENDPOINT`
   sends to that endpoint, not to Honeycomb.
4. **No key in the build.** A release build must have the key. Check without a print:
   `plutil -extract MTRHoneycombIngestKey raw <app>/Contents/Info.plist >/dev/null && echo present`.
   The release workflow stops when the secret is missing, so this is rare. A dev build needs the
   key from `.env` (see [telemetry.md](../telemetry.md#the-key-at-build-time-326)).
5. **The key was refused.** An answer 401 or 403 stops the sending and clears the queue until
   the app version changes. This happens when the key is deleted or lost its permission. Make a
   new key and release (section 6).
6. **Honeycomb.** Look at the usage page for a throttle or a full plan (20 million events in a
   month on the Free plan). Look at the dataset for new events.
7. **A test.** Open a dev build, press Cmd+E in Pages and close the editor. The trace
   `mtr.open` and `mtr.commit` must show in `mathtype-revival-dev` within about 5 minutes.
8. **Alert.** When the plan allows, the trigger "No events in 24 hours"
   ([triggers.json](honeycomb/triggers.json)) tells you at once.

## 5. Events are dropped

The event `mtr.telemetry.dropped` has `mtr.count`: how many items the app threw away because
its memory queue (500 items) was full. The oldest go first. The disk queue holds 1 MB and
keeps items for 7 days.

1. Chart "Events dropped by the exporter" (Health board). Which `service.version`? Which
   `mtr.install.id`?
2. One install with much more volume than the rest (chart "Volume by install")? Look at its
   events. A flow in a loop makes many spans.
3. Many installs, all after one release? A new span or event in that version sends too much.
   Count by `name` and `event.name` for that `service.version`. Keep spans to flows that a user
   starts (see [telemetry.md](../telemetry.md#environments-and-volume)).
4. Is Honeycomb answering 429 or 5xx? Then the app waits and the queue fills. Look at the usage
   page. The loss stops when the answers are 200 again.
5. Remember: the drop count comes in the next send. A very long outage loses its own count.

## 6. The ingest key is abused

Anyone can read the key from the shipped app. The signals (the charts "Volume by app version",
"Volume each day" and "Volume by install" of the Health board):

- events from a `service.version` that is not a released version;
- a column in the dataset's schema page that is not in the [semantic layer](semantic-layer.md);
- a day with more than 3 times the 7-day median of events;
- a throttle notice from Honeycomb.

What to do, in order:

1. Confirm with the charts and the schema page. The key can write only to the dataset
   `mathtype-revival` of its environment. Nothing else is at risk.
2. If the volume threatens the plan, stop it now: delete the key in Honeycomb. All installed
   versions then get 401 or 403 and stop sending until the next version. This is the remote off
   switch.
3. To go on: rotate the key ([telemetry.md](../telemetry.md#the-key-at-build-time-326)): make a
   new key in the same environment, without the permission to create datasets; put it in the
   secret `MTR_HONEYCOMB_INGEST_KEY` of the `release` environment; release; delete the old key.
4. Never write the key in an issue, a log or a file. A test scans the repository.
5. If it happens again after a rotation, build the proxy ([proxy-plan.md](proxy-plan.md), #331).

## 7. The definitions

The files in [honeycomb/](honeycomb/) are the exact definitions to enter by hand. The Free
plan has no query API for this. A chart is `calculations` (the operation and the column),
`filters`, `filter_combination`, `breakdowns`, `orders`, `limit` and `time_range` in seconds.
`granularity` is the size of one bucket in seconds. `show` says the chart type. No team name,
ID, address or key is in them.

| File | What |
|---|---|
| `calculated-fields.json` | The calculated fields (`commit_failed`, `is_slow_open`, `is_edit_again`). |
| `board-usage.json` | The board "MathType Revival: Usage". |
| `board-health.json` | The board "MathType Revival: Health". |
| `triggers.json` | The two triggers, and the ones for a larger plan. |

`scripts/tests/honeycomb-definitions-test.sh` checks that every column, breakdown, event and
span name in these files exists in the semantic layer, that an event or attribute is sent, and
that no key or email address is in the files. It also checks the `mtr.` names in this runbook.
Run it after each change of the layer.

### Names of issue 329 that do not exist, or have another name

| In the issue | In the code and layer |
|---|---|
| `error.code` | `mtr.error.code` (also `mtr.error.number`). `error.type` has the same value, only on the event `mtr.error`. |
| `name = mtr.app.install` (an event) | `event.name = mtr.app.install`. The name of a log record is `event.name`. `name` is the span name. |
| `duration_ms` | Not in the layer. Honeycomb makes it for spans. It is used as it is. |
| `is_root`, or "root" | Not in the layer. Use the filter `trace.parent_id does-not-exist`. |
| "AX granted" step of the funnel | No such event. Use `mtr.permission.ax` with `mtr.ax.granted = true`. |
| macOS | `os.version` (a resource field). |
| locale | `mtr.locale.language` and `mtr.locale.region`. |
| Pages version and variant for active installs | `mtr.pages.version` and `mtr.pages.variant` are on the spans `mtr.open` and `mtr.commit`, not on `mtr.app.active_day`. |
| `mtr.selection.state` | Exists, but on the child span `mtr.edit_again.read`, not on `mtr.open`. |
| "step name" | The steps are spans named `front`, `select`, `caret`, `paste`, `default`, `select_picture` and `baseline`. The attribute `mtr.step` is not sent. Group by `name`. |
| "share of edit-again" | No field. It is `mtr.open.mode = edit_again`. The new calculated field `is_edit_again` gives the share. |
| "palette use" | `mtr.palette.picks.<group>`, 22 columns, on the event `mtr.editor.closed`. |
| "preferences" | The event `mtr.prefs.changed` with `mtr.prefs.key` and `mtr.prefs.value`. |
| "crash-free installs for each version" | No field. Two charts give the two numbers. A crash event reports in the version that sent it (`service.version`); the version that crashed is `mtr.crash.app_version`. |
| "`mtr.telemetry.dropped`" | An event. The number is in `mtr.count`. |
| "at least 20 commits" in trigger 1 | A trigger has one calculation, so the count cannot be a second condition. Not in the definition. |
| `<slug>` and `<slug>-dev` | `mathtype-revival` and `mathtype-revival-dev` (docs/telemetry.md). |
| `mtr.app.second_instance` (not in the issue) | In the layer, but not sent yet. No definition uses it. |

## 8. Owner checklist (Honeycomb web page)

The agent cannot do these. Do each step in `mathtype-revival-dev` first. Repeat in
`mathtype-revival` when it works.

1. Check that the ingest key of each environment cannot create datasets, and that the dataset
   `mathtype-revival` exists in both.
2. Send test events: run a dev build (key from `.env`), press Cmd+E in Pages, close the editor,
   quit the app. Wait 5 minutes. Check in the query builder that the columns of the layer show
   up (`mtr.outcome`, `mtr.install.id`, `event.name`).
3. Make the calculated fields of [calculated-fields.json](honeycomb/calculated-fields.json) in
   Dataset settings > Schema. Run a query that uses each one.
4. Make the two boards. For each chart in
   [board-usage.json](honeycomb/board-usage.json) and
   [board-health.json](honeycomb/board-health.json), build the query in the query builder and
   add it to the board. Name the boards as in the files.
5. Check the three things that the agent could not check: the log record filter works with
   `event.name` (not `name`); the operator `starts-with` is on `trace.trace_id`; the chart
   "Share of edit-again opens" and the heatmaps show data.
6. Make the two triggers of [triggers.json](honeycomb/triggers.json). Send both to your own
   email. In the dev environment, fire each one with a test event and check that the email
   arrives.
7. If the plan allows more: the trigger "No events in 24 hours" and the service level
   objective (make the calculated field `commit_ok` first).
8. Test the runbook: take a failed flow of the dev build (for example, close the editor with
   Pages quit), copy the reference from the alert, and find its trace with section 1. Then find
   the same lines in `diagnostics.jsonl`.
9. After the first release with the key, check the release environment: the boards show data
   from a release build.
10. After each release, look at the Health board: the new `service.version` must show, and the
    failure rate of the new version must be near the old one.
11. Rotate the key at each release (section 6), and delete the old key when old versions may
    stop sending.
