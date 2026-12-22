# The report relay (#371)

Help > Report a Bug sends the user's report to a small Cloudflare Worker, the relay, which files it
as an issue in this repository. The app holds no token and never shows GitHub to the user. The code
is in [relay/](../relay/).

```
app (Send) --HTTPS JSON--> relay --GitHub REST, token--> issue (labels bug, from-app)
     <-- 201 {"number": N} --      "Thank you. Report #N was sent."
```

If the relay cannot be reached, or answers 429 or 5xx, the app keeps the report in
`~/Library/Application Support/<bundle id>/Reports/` (at most 20) and sends it again at the next
launch and every 30 minutes. It tells the user "Your report will be sent when you are online." Any
other 4xx drops the report. Only one send of the queue runs at a time (#511). A report leaves the queue
when the relay has answered: if the app quits, or the connection breaks, before the answer, the report goes
out again, so that no report is lost. Two issues with the same Report ID are the same report.

## What the relay does

- Accepts only `POST /report`, at most 64 KiB, JSON schema 1 (`FIELDS` in `relay/src/relay.js`).
  Fields outside the schema are dropped; a missing or wrong field is a 400.
- Limits: 3 reports a minute per install ID, 30 a minute in all (`[[ratelimits]]` in
  `relay/wrangler.toml`). Over the limit: 429, and the app tries again later.
- Files the issue with the user's text and the diagnostics in code blocks, so they cannot mention
  people, link issues or change the page. The title is the first line of the text.
- Never publishes the email or the install ID. The email goes to the `CONTACTS` KV store for 180
  days, keyed `report:<number>`, if that store is bound; otherwise it is dropped.
- Logs no report content; Worker observability is off.

## Owner steps (not done; nothing is deployed)

1. A Cloudflare account, and `cd relay && npm install && npx wrangler login`.
2. A token that can only create issues here: a fine-grained personal access token with access to
   `johnib/mathtype-revival` only and the permission Issues: Read and write (or a GitHub App with
   the same permission, installed on this repository only).
3. The labels: `gh label create from-app --description "Sent from the app's Report a Bug form"`
   (`bug` exists).
4. `npx wrangler secret put GITHUB_TOKEN` and paste the token. It is never in a file.
5. Optional, for replies: `npx wrangler kv namespace create CONTACTS`, then put its id in the
   `[[kv_namespaces]]` block of `relay/wrangler.toml`. Read an email with
   `npx wrangler kv key get --binding CONTACTS report:<number> --remote`.
6. `npx wrangler deploy`. Note the address (`https://mathtype-revival-report-relay.<account>.workers.dev`,
   or a route on your own domain).
7. Build releases with `MTR_REPORT_ENDPOINT=https://<address>/report` (scripts/bundle.sh puts it in
   Info.plist as `MTRReportEndpoint`; only https is used).
8. Check once: send a report from the app, see the issue, close it.

To stop reports at once: `npx wrangler delete`, or revoke the token. The app then keeps the reports
in its queue.

## Tests

- `cd relay && npm test`: unit tests with a fake GitHub (`node --test`); no network.
- Local end to end, no real issue:

  ```sh
  cd relay
  printf 'GITHUB_TOKEN=dummy\nGITHUB_API=http://127.0.0.1:8788\n' > .dev.vars
  node test/fake-github.mjs 8788 &      # prints each issue it gets
  npx wrangler dev --port 8787 &
  MTR_RELAY_URL=http://127.0.0.1:8787/report swift test --filter liveRelaySend   # from the repo root
  ```

  `.dev.vars` is ignored by git. The fourth report in a minute from one install gets a 429.
- App side: `Tests/EditorUITests/BugReportTests.swift` (fake relay; the queue, the limits, the
  messages, the form flow).
