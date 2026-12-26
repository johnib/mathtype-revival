# Telemetry semantic layer

Every name the app can send, generated from `docs/telemetry/semantic-layer/*.json` (the
source; edit it, then `MTR_RENDER_SEMANTIC_LAYER=1 swift test --filter SemanticLayer`).
Tests keep it equal to the code (`Tests/TelemetryTests/SemanticLayerTests.swift`).
Release builds send these until the user turns telemetry off; see [PRIVACY.md](../../PRIVACY.md).

Privacy classes: `closed-token` one value of a closed list in the code; `number`;
`flag`; `version` x.y.z; `code-location` frames or a hash of frames of our own binary
(no names, no paths); `pseudonymous-id` a random ID; `random-id` new at each launch;
`build` facts of the build or OS; `locale` the language and region codes.

## Events (OTLP log records)

| Event | Status | Attributes | Description |
|---|---|---|---|
| `mtr.app.install` | sent |  | The first launch (no version stored before). |
| `mtr.app.update` | sent | `mtr.update.from_version` | The first launch of a new version. |
| `mtr.app.launch` | sent | `mtr.launch.ms`, `mtr.ax.granted`, `mtr.hotkey.ok`, `mtr.fast_insert` | A launch. |
| `mtr.app.active_day` | sent |  | The first use on a UTC day (at launch, at activation, and hourly while the app runs). |
| `mtr.app.second_instance` | not sent yet (no way yet to tell a hand-over from a reopen) |  | A second copy of the app handed over to this one. |
| `mtr.permission.ax` | sent | `mtr.ax.change`, `mtr.ax.granted`, `mtr.ax.trigger`, `mtr.ax.granted_after`, `mtr.ax.pages` | The Accessibility permission: its state at launch, the alert, Open System Settings, granted later. |
| `mtr.hotkey.register_failed` | sent | `mtr.os_status` | Cmd+E could not be set up (another app holds it). |
| `mtr.keyhold.tap_unavailable` | sent |  | The keyboard event tap could not be made. |
| `mtr.editor.closed` | sent | `mtr.editor.outcome`, `mtr.editor.open_seconds`, `mtr.editor.shortcut_count`, `mtr.editor.undo_count`, `mtr.editor.key_count`, `mtr.editor.key_slow_count`, `mtr.editor.key_p50_ms`, `mtr.editor.key_p95_ms`, `mtr.editor.key_max_ms`, `mtr.editor.pick_count`, `mtr.editor.pick_slow_count`, `mtr.editor.pick_p50_ms`, `mtr.editor.pick_p95_ms`, `mtr.editor.pick_max_ms`, `mtr.editor.pointer_count`, `mtr.editor.pointer_slow_count`, `mtr.editor.pointer_p50_ms`, `mtr.editor.pointer_p95_ms`, `mtr.editor.pointer_max_ms`, `mtr.editor.panel_count`, `mtr.editor.panel_slow_count`, `mtr.editor.panel_p50_ms`, `mtr.editor.panel_p95_ms`, `mtr.editor.panel_max_ms`, `mtr.editor.key_first_ms`, `mtr.editor.layout_p95_ms`, `mtr.editor.layout_max_ms`, `mtr.editor.draw_p95_ms`, `mtr.editor.draw_max_ms`, `mtr.editor.ready_ms`, `mtr.editor.slow_pass_count`, `mtr.editor.freeze_count`, `mtr.editor.freeze_max_ms`, `mtr.editor.freeze_max_cause`, `mtr.app.uptime`, `mtr.equation.size`, `mtr.palette.picks.relational`, `mtr.palette.picks.spaces`, `mtr.palette.picks.embellishments`, `mtr.palette.picks.operators`, `mtr.palette.picks.arrows`, `mtr.palette.picks.logical`, `mtr.palette.picks.setTheory`, `mtr.palette.picks.miscellaneous`, `mtr.palette.picks.greekLower`, `mtr.palette.picks.greekUpper`, `mtr.palette.picks.fences`, `mtr.palette.picks.fractions`, `mtr.palette.picks.scripts`, `mtr.palette.picks.sums`, `mtr.palette.picks.integrals`, `mtr.palette.picks.bars`, `mtr.palette.picks.labeledArrows`, `mtr.palette.picks.products`, `mtr.palette.picks.matrices`, `mtr.palette.picks.boxes`, `mtr.palette.picks.small_bar`, `mtr.palette.picks.tabbed_bar` | An editor window closed: its outcome, open time, feature counts, and how fast it answered. |
| `mtr.export.copied` | sent | `mtr.export.format` | Edit > Copy or Copy as LaTeX / MathML. |
| `mtr.prefs.changed` | sent | `mtr.prefs.key`, `mtr.prefs.value` | A counted preference changed (fast insert, the View toggles, zoom, the preference dialogs). |
| `mtr.error` | sent | `error.type`, `mtr.error.code`, `mtr.error.number`, `mtr.error.source`, `mtr.severity` | An error outside a flow, once per code and source per UTC day. |
| `mtr.crash` | sent | `mtr.crash.exception_type`, `mtr.crash.exception_code`, `mtr.crash.signal`, `mtr.crash.app_version`, `mtr.stack.hash`, `mtr.stack.top_frames` | A crash from MetricKit. |
| `mtr.hang` | sent | `mtr.hang.ms`, `mtr.crash.app_version`, `mtr.stack.hash`, `mtr.stack.top_frames` | A hang from MetricKit. |
| `mtr.stall` | sent | `mtr.stall.ms`, `mtr.stall.phase` | The main thread did not answer for more than 1 s. |
| `mtr.daily_metrics` | sent | `mtr.daily.launch_ms`, `mtr.daily.hang_count`, `mtr.daily.app_version` | One day's MetricKit metrics. |
| `mtr.telemetry.dropped` | sent | `mtr.count` | Events the exporter dropped because its memory was full. |
| `mtr.telemetry.enabled` | sent |  | The user turned telemetry on again in Privacy settings (sent once, then; a no sends nothing). |

## Spans (OTLP traces)

Each flow is one trace. Every span has `mtr.outcome`; a failed one has `mtr.error.code` and
`mtr.error.number`.

| Span | Kind | Attributes | Description |
|---|---|---|---|
| `mtr.open` | flow | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.open.source`, `mtr.open.mode`, `mtr.open.refused_reason`, `mtr.open.keys_replayed`, `mtr.app.active`, `mtr.pages.version`, `mtr.pages.variant`, `mtr.activation.ax_frontmost_ok`, `mtr.open.queue_ms`, `mtr.open.read_ms`, `mtr.open.window_ms`, `mtr.open.keyboard_ms` | Cmd+E or the menu opens the editor. |
| `mtr.edit_again.read` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.selection.state`, `mtr.selection.read_stage`, `mtr.selection.read_error`, `mtr.selection.read_failures`, `mtr.selection.read_max_ms` | The open reads the selected equation from Pages. |
| `mtr.document_name` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number` | The open reads the document window title in the background, for the editor title; the title is never logged or sent. |
| `mtr.commit` | flow | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.ax.step`, `mtr.ax.error`, `mtr.pages.version`, `mtr.pages.variant`, `mtr.commit.kind`, `mtr.commit.target`, `mtr.commit.pasted`, `mtr.baseline.path`, `mtr.pages.relaunched`, `mtr.selection.unknown`, `mtr.fast_insert`, `mtr.ax.granted`, `mtr.pages.ui_language`, `mtr.equation.size`, `mtr.keyhold.kept`, `mtr.keyhold.dropped_shortcuts`, `mtr.menu_lookup.failed`, `mtr.selection.read_stage`, `mtr.selection.read_error`, `mtr.selection.read_failures`, `mtr.selection.read_max_ms`, `mtr.ax.pages`, `mtr.mouse.press_after_ms`, `mtr.mouse.source`, `mtr.commit.wait_ms`, `mtr.commit.picture_ms` | Close and Return, or Update. |
| `mtr.remove` | flow | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.commit.target`, `mtr.fast_insert`, `mtr.ax.granted` | An emptied equation is removed from Pages. |
| `mtr.native_insert` | flow | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.ax.step`, `mtr.ax.error`, `mtr.native.unsupported_count` | Insert as Pages Equation. |
| `mtr.test_insert` | flow | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.ax.step`, `mtr.ax.error`, `mtr.channel` | Debug > Insert Test Equation (debug builds). |
| `mtr.baseline_shift` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number` | The commit sets the picture's baseline shift. |
| `mtr.native.open_dialog` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number` | The native insert opens Pages' equation dialog. |
| `mtr.native.fill_text` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number` | The native insert fills the dialog's LaTeX field. |
| `mtr.native.press_insert` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number` | The native insert presses Insert. |
| `mtr.alert` | child | `mtr.outcome`, `mtr.error.code`, `mtr.error.number`, `mtr.alert.shown`, `mtr.alert.deferred`, `mtr.alert.action` | The alert of a failed flow, in that flow's trace. |
| `front` | step | `mtr.outcome` | Pages comes to the front. |
| `select` | step | `mtr.outcome` | The old picture is selected. |
| `caret` | step | `mtr.outcome` | The caret is placed. |
| `paste` | step | `mtr.outcome` | The picture is pasted. |
| `default` | step | `mtr.outcome` | The place for the picture is ready, with the default baseline shift (Use Default when it had another one). |
| `select_picture` | step | `mtr.outcome` | The new picture is selected. |
| `baseline` | step | `mtr.outcome` | The baseline shift is set. |

## Attributes

| Attribute | Type | Values | Unit | On | Absent when | Privacy | Source |
|---|---|---|---|---|---|---|---|
| `error.type` | token | `no_accessibility_permission` `hot_key_registration` `event_tap_unavailable` `event_creation` `pages_not_running` `pages_not_frontmost` `no_pages_window` `pages_shows_dialog` `pasteboard_write` `no_text_caret` `keys_not_handled` `no_copy_answer` `selection_changed` `selection_not_only_equation` `pages_lost_front` `pages_lost_front_pasted` `clipboard_changed` `mouse_used` `clipboard_not_here` `insert_not_confirmed` `pages_showed_dialog_during_insert` `inserted_but_not_finished` `equation_not_found` `ax_call` `ax_timeout` `ax_element_not_found` `value_mismatch` `unsupported_in_pages_equation` `equation_text_not_taken` `pdf_build_failed` `payload_decode_failed` `font_check_timeout` `unknown` | - | `mtr.error` | Never absent on mtr.error. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.crash.exception_type` | int | integer | - | `mtr.crash` | The payload has no exception type. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.crash.exception_code` | int | integer | - | `mtr.crash` | The payload has no exception code. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.crash.signal` | int | integer | - | `mtr.crash` | The payload has no signal. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.crash.app_version` | version | x.y.z | - | `mtr.crash`, `mtr.hang` | The payload's version is not x.y.z. | version | `Sources/Telemetry/CrashReports.swift` |
| `mtr.hang.ms` | int | integer | ms | `mtr.hang` | The payload has no hang duration. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.stack.hash` | hash | 16 hex | - | `mtr.crash`, `mtr.hang` | Never absent on mtr.crash and mtr.hang. | code-location | `Sources/Telemetry/CrashReports.swift` |
| `mtr.stack.top_frames` | frames | `<UUID>+0x<hex>` list | - | `mtr.crash`, `mtr.hang` | Empty array when no frame is in our binary. | code-location | `Sources/Telemetry/CrashReports.swift` |
| `mtr.daily.launch_ms` | int | integer | ms | `mtr.daily_metrics` | No launch that day. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.daily.hang_count` | int | integer | - | `mtr.daily_metrics` | Never absent on mtr.daily_metrics. | number | `Sources/Telemetry/CrashReports.swift` |
| `mtr.daily.app_version` | version | x.y.z | - | `mtr.daily_metrics` | The payload's version is not x.y.z. | version | `Sources/Telemetry/CrashReports.swift` |
| `mtr.error.code` | token | `no_accessibility_permission` `hot_key_registration` `event_tap_unavailable` `event_creation` `pages_not_running` `pages_not_frontmost` `no_pages_window` `pages_shows_dialog` `pasteboard_write` `no_text_caret` `keys_not_handled` `no_copy_answer` `selection_changed` `selection_not_only_equation` `pages_lost_front` `pages_lost_front_pasted` `clipboard_changed` `mouse_used` `clipboard_not_here` `insert_not_confirmed` `pages_showed_dialog_during_insert` `inserted_but_not_finished` `equation_not_found` `ax_call` `ax_timeout` `ax_element_not_found` `value_mismatch` `unsupported_in_pages_equation` `equation_text_not_taken` `pdf_build_failed` `payload_decode_failed` `font_check_timeout` `unknown` | - | `spans`, `mtr.error` | The span ended without an error; never absent on mtr.error. | closed-token | `Sources/Telemetry/Export/OTLP.swift` |
| `mtr.error.number` | int | integer | - | `spans`, `mtr.error` | The span ended without an error; never absent on mtr.error. | number | `Sources/Telemetry/Export/OTLP.swift` |
| `mtr.error.user_fixable` | bool | true, false | - | - | Not emitted: no event uses it yet. | flag | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.outcome` | token | `ok` `refused` `nothing_inserted` `result_unknown` `inserted_not_finished` `cancelled` | - | `spans` | Never absent on spans. | closed-token | `Sources/Telemetry/Export/OTLP.swift` |
| `mtr.flow` | token | `mtr.open` `mtr.edit_again.read` `mtr.document_name` `mtr.commit` `mtr.remove` `mtr.native_insert` `mtr.test_insert` `mtr.baseline_shift` `mtr.native.open_dialog` `mtr.native.fill_text` `mtr.native.press_insert` `mtr.alert` | - | - | Not emitted: no event uses it yet. | closed-token | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.step` | token | `front` `select` `caret` `paste` `default` `select_picture` `baseline` | - | - | Not emitted: no event uses it yet. | closed-token | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.ax.step` | token | `pages_window` `format_inspector` `format_toolbar_button` `format_inspector_menu` `format_text_tab` `text_tab` `style_sub_tab` `more_text_options_button` `more_text_options_popover` `popover` `late_popover` `popover_close` `gear_close` `baseline_shift_field` `baseline_shift` `baseline_shift_focus` `baseline_shift_value` `inspector_scroll` `baseline_menu` `baseline_use_default` `baseline_raise` `baseline_lower` `zero_width_space_select` `equation_dialog` `equation_dialog_close` `insert_equation_dialog` `closed_equation_dialog` `insert_equation_menu` `insert_button` `insert_button_enabled` `cancel_button` `equation_text` `equation_text_focus` | - | `mtr.commit`, `mtr.native_insert`, `mtr.test_insert` | The flow did not fail in an Accessibility step. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.ax.error` | int | integer | - | `mtr.commit`, `mtr.native_insert`, `mtr.test_insert` | The flow did not fail in an Accessibility call. | number | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.duration.bucket` | token | `lt_50` `50_100` `100_250` `250_500` `500_1000` `1000_2500` `2500_5000` `5000_10000` `ge_10000` | - | - | Not emitted: no event uses it yet. | closed-token | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.duration.ms` | int | integer | ms | - | Not emitted: no event uses it yet. | number | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.count` | int | integer | - | `mtr.telemetry.dropped` | Never absent on mtr.telemetry.dropped. | number | `Sources/Telemetry/Export/OTLPExporter.swift` |
| `mtr.size.class` | token | `xs` `s` `m` `l` | - | - | Not emitted: no event uses it yet. | closed-token | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.open.source` | token | `hot_key` `status_menu` `reopen` `launch_hook` | - | `mtr.open` | The open did not reach the editor. | closed-token | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.open.mode` | token | `new` `edit_again` `selection_unreadable` `resume_parked` `already_open` | - | `mtr.open` | The open was refused first. | closed-token | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.open.refused_reason` | token | `no_ax` `not_pages` `selection_has_text` `clipboard_not_here` `busy` | - | `mtr.open` | The open was not refused. | closed-token | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.open.keys_replayed` | int | integer | - | `mtr.open` | No key hold ran. | number | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.app.active` | bool | true, false | - | `mtr.open` | The open did not reach the editor. | flag | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.pages.version` | version | x.y.z | - | `mtr.open`, `mtr.commit` | Pages' version is not x.y.z or Pages is not running. | version | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.pages.variant` | token | `pages` `creator_studio` | - | `mtr.open`, `mtr.commit` | Pages is not running. | closed-token | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.selection.state` | token | `none` `object` `text` `unknown_busy` `mixed` `error` | - | `mtr.edit_again.read` | The read did not run. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.commit.kind` | token | `close` `update` | - | `mtr.commit` | Never absent on mtr.commit. | closed-token | `Sources/EditorUI/EditorWindowController.swift` |
| `mtr.commit.target` | token | `caret` `selection` `object` `last_insert` | - | `mtr.commit`, `mtr.remove` | Never absent on mtr.commit. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.commit.pasted` | bool | true, false | - | `mtr.commit` | The commit stopped before the paste step. | flag | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.baseline.path` | token | `menu` `popover` `none` | - | `mtr.commit` | Never absent on mtr.commit. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.pages.relaunched` | bool | true, false | - | `mtr.commit` | Never absent on mtr.commit. | flag | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.selection.unknown` | bool | true, false | - | `mtr.commit` | Never absent on mtr.commit. | flag | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.fast_insert` | bool | true, false | - | `mtr.commit`, `mtr.remove`, `mtr.app.launch` | Never absent on mtr.commit, mtr.remove and mtr.app.launch. | flag | `Sources/EditorUI/EditorWindowController.swift` |
| `mtr.ax.granted` | bool | true, false | - | `mtr.commit`, `mtr.remove`, `mtr.app.launch`, `mtr.permission.ax` | Never absent on mtr.commit, mtr.app.launch and mtr.permission.ax. | flag | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.ax.pages` | token | `granted` `not_for_pages` `off` | - | `mtr.commit`, `mtr.permission.ax` | On granted_later and settings_opened. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.selection.read_stage` | token | `menu_bar` `titles` `edit_menu` `copy_item` `enabled_state` | - | `mtr.edit_again.read`, `mtr.commit` | Each read of the selection got an answer. | closed-token | `Sources/Diagnostics/CommitTrace.swift` |
| `mtr.selection.read_error` | int | integer | - | `mtr.edit_again.read`, `mtr.commit` | Each read of the selection got an answer. | number | `Sources/Diagnostics/CommitTrace.swift` |
| `mtr.selection.read_failures` | int | integer | - | `mtr.edit_again.read`, `mtr.commit` | Each read of the selection got an answer. | number | `Sources/Diagnostics/CommitTrace.swift` |
| `mtr.selection.read_max_ms` | int | integer | ms | `mtr.edit_again.read`, `mtr.commit` | Each read of the selection got an answer. | number | `Sources/Diagnostics/CommitTrace.swift` |
| `mtr.mouse.source` | token | `event_tap` `button_state` | - | `mtr.commit` | No click stopped the flow. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.mouse.press_after_ms` | int | integer | ms | `mtr.commit` | No click stopped the flow. | number | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.pages.ui_language` | token | `en` `other` | - | `mtr.commit` | Pages' language could not be read. | closed-token | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.equation.size` | token | `xs` `s` `m` `l` | - | `mtr.commit`, `mtr.editor.closed` | Never absent on these. | closed-token | `Sources/EditorUI/EditorWindowController.swift` |
| `mtr.keyhold.kept` | int | integer | - | `mtr.commit` | No key hold ran. | number | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.keyhold.dropped_shortcuts` | int | integer | - | `mtr.commit` | No key hold ran. | number | `Sources/PagesBridge/PagesHost.swift` |
| `mtr.activation.ax_frontmost_ok` | bool | true, false | - | `mtr.open` | The open did not need Accessibility to come to the front. | flag | `Sources/PagesBridge/Activation.swift` |
| `mtr.menu_lookup.failed` | token | `edit_copy` `format_baseline` | - | `mtr.commit` | Every menu lookup worked. | closed-token | `Sources/Diagnostics/CommitTrace.swift` |
| `mtr.front_app` | token | `pages` `self` `other` `none` | - | - | Not emitted: no event uses it yet. | closed-token | `Sources/Diagnostics/Diag.swift` |
| `mtr.editor.outcome` | token | `commit` `empty_remove` `no_commit` `standalone` | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.open_seconds` | token | `lt_10` `10_60` `60_300` `300_1800` `ge_1800` | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.shortcut_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.undo_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_slow_count` | int | integer | - | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_p50_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_p95_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_max_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pick_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pick_slow_count` | int | integer | - | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pick_p50_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pick_p95_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pick_max_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pointer_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pointer_slow_count` | int | integer | - | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pointer_p50_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pointer_p95_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.pointer_max_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.panel_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.panel_slow_count` | int | integer | - | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.panel_p50_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.panel_p95_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.panel_max_ms` | int | integer | ms | `mtr.editor.closed` | No such input was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.key_first_ms` | int | integer | ms | `mtr.editor.closed` | No key was shown in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.layout_p95_ms` | int | integer | ms | `mtr.editor.closed` | No change in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.layout_max_ms` | int | integer | ms | `mtr.editor.closed` | No change in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.draw_p95_ms` | int | integer | ms | `mtr.editor.closed` | No change in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.draw_max_ms` | int | integer | ms | `mtr.editor.closed` | No change in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.ready_ms` | int | integer | ms | `mtr.editor.closed` | Closed before that, or it never had the keyboard. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.slow_pass_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.freeze_count` | int | integer | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.freeze_max_ms` | int | integer | ms | `mtr.editor.closed` | No freeze in the window. | number | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.editor.freeze_max_cause` | token | `key` `pick` `pointer` `panel` `commit` `other` | - | `mtr.editor.closed` | No freeze in the window. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.app.uptime` | token | `lt_1` `1_8` `8_24` `ge_24` | - | `mtr.editor.closed` | Never absent on mtr.editor.closed. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.open.queue_ms` | int | integer | ms | `mtr.open` | Not opened by Cmd+E. | number | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.open.read_ms` | int | integer | ms | `mtr.open` | The open did not get to the keyboard, or an open editor came to the front. | number | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.open.window_ms` | int | integer | ms | `mtr.open` | The open did not get to the keyboard, or an open editor came to the front. | number | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.open.keyboard_ms` | int | integer | ms | `mtr.open` | The open did not get to the keyboard, or an open editor came to the front. | number | `Sources/Diagnostics/OpenTrace.swift` |
| `mtr.commit.wait_ms` | int | integer | ms | `mtr.commit` | The picture could not be made. | number | `Sources/EditorUI/EditorWindowController.swift` |
| `mtr.commit.picture_ms` | int | integer | ms | `mtr.commit` | The picture could not be made. | number | `Sources/EditorUI/EditorWindowController.swift` |
| `mtr.export.format` | token | `latex` `mathml` `picture` | - | `mtr.export.copied` | Never absent on mtr.export.copied. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.prefs.key` | token | `fast_insert` `toolbar_part` `toolbar` `ruler` `show_all` `show_nesting` `zoom` `define_styles` `define_sizes` `define_spacing` `functions_recognized` `customize_keyboard` `cut_copy` `workspace` `edit_color_menu` | - | `mtr.prefs.changed` | Never absent on mtr.prefs.changed. | closed-token | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.prefs.value` | bool | true, false | - | `mtr.prefs.changed` | For a dialog (only that it changed), never for Functions Recognized or Customize Keyboard. | flag | `Sources/Diagnostics/FeatureUse.swift` |
| `mtr.palette.picks.relational` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.spaces` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.embellishments` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.operators` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.arrows` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.logical` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.setTheory` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.miscellaneous` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.greekLower` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.greekUpper` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.fences` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.fractions` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.scripts` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.sums` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.integrals` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.bars` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.labeledArrows` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.products` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.matrices` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.boxes` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.small_bar` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.palette.picks.tabbed_bar` | int | integer | - | `mtr.editor.closed` | No pick from it in the window. | number | `Sources/EditorUI/Palettes/PaletteInstall.swift` |
| `mtr.update.from_version` | version | x.y.z | - | `mtr.app.update` | The stored version is not x.y.z. | version | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.launch.ms` | int | integer | ms | `mtr.app.launch` | Never absent on mtr.app.launch. | number | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.hotkey.ok` | bool | true, false | - | `mtr.app.launch` | Never absent on mtr.app.launch. | flag | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.ax.change` | token | `launch_state` `alert_shown` `settings_opened` `granted_later` | - | `mtr.permission.ax` | Never absent on mtr.permission.ax. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.ax.trigger` | token | `hotkey` `commit` | - | `mtr.permission.ax` | On launch_state, and on granted_later when no alert was shown. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.ax.granted_after` | token | `lt_1` `1_5` `5_30` `30_120` `ge_120` | - | `mtr.permission.ax` | Only on granted_later. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.os_status` | int | integer | - | `mtr.hotkey.register_failed` | Never absent on mtr.hotkey.register_failed. | number | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.error.source` | token | `hotkey` `keyhold` `editor` `app` | - | `mtr.error` | Never absent on mtr.error. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.severity` | token | `error` `fault` | - | `mtr.error` | Never absent on mtr.error. | closed-token | `Sources/Diagnostics/Lifecycle.swift` |
| `mtr.crash.frames` | frames | `<UUID>+0x<hex>` list | - | - | Never emitted. | code-location | `Sources/Diagnostics/Telemetry.swift` |
| `mtr.native.unsupported_count` | int | integer | - | `mtr.native_insert` | The native insert did not reach the LaTeX check. | number | `Sources/PagesBridge/PagesEquationDialog.swift` |
| `mtr.channel` | token | `debug` `release` | - | `mtr.test_insert` | Never absent on mtr.test_insert. | closed-token | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.alert.shown` | bool | true, false | - | `mtr.alert` | The alert was deferred and not shown yet. | flag | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.alert.deferred` | bool | true, false | - | `mtr.alert` | Never absent on mtr.alert. | flag | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.alert.action` | token | `ok` `show_pages` `open_settings` `cancel` | - | `mtr.alert` | The alert was not answered. | closed-token | `Sources/MathTypeRevival/AppDelegate.swift` |
| `mtr.stall.ms` | token | `lt_50` `50_100` `100_250` `250_500` `500_1000` `1000_2500` `2500_5000` `5000_10000` `ge_10000` | - | `mtr.stall` | Never absent on mtr.stall. | closed-token | `Sources/Diagnostics/StallWatchdog.swift` |
| `mtr.stall.phase` | phase | `<flow>.<step>`, `<flow>`, `idle` | - | `mtr.stall` | Never absent on mtr.stall. | closed-token | `Sources/Diagnostics/StallWatchdog.swift` |

## Resource (on every event and span)

| Attribute | Type | Description | Privacy |
|---|---|---|---|
| `service.name` | string | The service: mathtype-revival (until the product name, #274). | build |
| `service.version` | version | App version. | build |
| `service.instance.id` | uuid | Random ID, new at each launch and with each new install ID. | random-id |
| `deployment.environment.name` | token | release or dev. | build |
| `os.type` | token | darwin. | build |
| `os.version` | version | macOS version. | build |
| `host.arch` | token | arm64 or amd64. | build |
| `device.model.identifier` | string | The model of the Mac (hw.model), for example Mac14,2. | build |
| `mtr.build` | string | Build number (CFBundleVersion). | build |
| `mtr.commit` | string | Git commit of the build. | build |
| `mtr.channel` | token | release or dev. | build |
| `mtr.install.id` | uuid | Random install ID; Reset ID or consent off and on makes a new one. | pseudonymous-id |
| `mtr.install.age` | token | Install age class. | closed-token |
| `mtr.locale.language` | string | Language code of the user's locale (for example en). | locale |
| `mtr.locale.region` | string | Region code of the user's locale (for example US). | locale |
| `event.name` | event | The event name on each log record (OpenTelemetry). | closed-token |

## Release downloads (from GitHub, not from the app)

`scripts/release-stats.sh` reads these public counts, and sends them with `--send`. The app and
its users have no part in it.

| Event | Status | Attributes | Description |
|---|---|---|---|
| `mtr.release.downloads` | sent | `mtr.release.tag`, `mtr.release.asset_name`, `mtr.release.asset_kind`, `mtr.release.download_count` | The download count of one asset of one GitHub release, at the time of the run. |

| Attribute | Type | Values | Unit | On | Absent when | Privacy | Source |
|---|---|---|---|---|---|---|---|
| `mtr.release.tag` | string | - | - | `mtr.release.downloads` | Never absent. | build | `scripts/release-stats.sh` |
| `mtr.release.asset_name` | string | - | - | `mtr.release.downloads` | Never absent. | build | `scripts/release-stats.sh` |
| `mtr.release.asset_kind` | token | `app_zip` `dsym` `checksums` `other` | - | `mtr.release.downloads` | Never absent. | closed-token | `scripts/release-stats.sh` |
| `mtr.release.download_count` | int | integer | - | `mtr.release.downloads` | Never absent. | number | `scripts/release-stats.sh` |
