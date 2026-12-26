#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-MITNC-1.0
# Runs Claude Code for agents/$AGENT with read tools only. Writes out/transcript.jsonl:
# it has private data, so it must never go into the public log.
set -euo pipefail
cd "$(dirname "$0")/.."
dir="agents/${AGENT:?}"
: "${MCP_KEY:?the MCP secret of this agent is missing}"
: "${CLAUDE_CODE_OAUTH_TOKEN:?the secret CLAUDE_CODE_OAUTH_TOKEN is missing}"
mkdir -p out
claude -p "$(cat agents/common.md "$dir/prompt.md")" \
  --settings agents/settings.json \
  --restricted --strict-mcp-config --mcp-config "$dir/mcp.json" \
  --tools "Read,Grep,Glob" \
  --allowedTools "Read,Grep,Glob,$(jq -r '.allowedTools | join(",")' "$dir/agent.json")" \
  --permission-mode dontAsk --model "$(jq -r .model "$dir/agent.json")" \
  --json-schema "$(cat agents/schema.json)" \
  --output-format stream-json --verbose < /dev/null > out/transcript.jsonl
