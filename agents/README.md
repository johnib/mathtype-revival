# Scheduled agents

Each agent investigates a source of data, checks that no issue covers what it found, and files the new
problems as issues in this repository.

```
schedule -> .github/workflows/agent-<name>.yml -> agent-run.yml (GitHub runner)
  1. get the source and all issues
  2. claude -p: read tools + the MCP server of the agent
     no shell, no web, no GitHub token
  3. file-issues.mjs: check the report, drop the duplicates, clean the text, file the issues
```

| Agent | When | What |
|---|---|---|
| `telemetry` | Each day, 05:23 UTC. GitHub can start it many hours late. | It finds problems of real users in the [telemetry](../docs/telemetry.md). |

## Add an agent

1. Make `agents/<name>/prompt.md`: the data, the steps and the rules of this agent. The rules in
   [common.md](common.md) come before it.
2. Make `agents/<name>/mcp.json`. The key is `${MCP_KEY}`.
3. Make `agents/<name>/agent.json`:
   - the model, the labels of its issues, and the allowed tools (read only);
   - `requiredTool` and `dataPattern`: the job fails when no call of that tool gives a result that matches;
   - `requiredInput`: [guard.mjs](guard.mjs) blocks each MCP call with other values. Use it to keep the
     agent in its own data.
4. Copy `.github/workflows/agent-telemetry.yml`. Change the name, the time and the inputs.
5. Add its key to the environment `agents`. Merge, then run it with `-f dry_run=true`.

## Secrets (environment `agents`, only for `main`)

| Secret | What |
|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | From `claude setup-token`. |
| `HONEYCOMB_MCP_KEY` | A Honeycomb management key as `<key ID>:<key secret>`, with only read access to Model Context Protocol and Environments. |

## Know this

- Run it now: `gh workflow run agent-telemetry.yml -f dry_run=true`.
- The logs and the issues are public. The transcript has private data: never print or upload it. The
  script removes IDs and private links from each issue.
- The Honeycomb key can read all environments of the team. `guard.mjs` permits only `mathtype-revival`.
- The data is untrusted: anyone can send events with the key in the app. This is why the Claude step has
  no GitHub token and no tool that writes.
- A job that cannot read its data fails. It never says "no problems" then.
- Tests: `node --test agents/*.test.mjs`.
