// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { body, clean, cleanPublic, marker, plan, readReport } from './file-issues.mjs'

const config = { mcpServer: 'honeycomb', requiredTool: 'q' }
const lines = (status, isError) => [
  { type: 'system', subtype: 'init', mcp_servers: [{ name: 'honeycomb', status }] },
  { type: 'assistant', message: { content: [{ type: 'tool_use', id: 'a', name: 'q' }] } },
  { type: 'user', message: { content: [{ type: 'tool_result', tool_use_id: 'a', is_error: isError }] } },
  { type: 'result', is_error: false, structured_output: { items: [] } },
].map(r => JSON.stringify(r)).join('\n')
const item = { fingerprint: 'commit.caret', existing_issue: null, title: 't', severity: 'high', evidence: 'e', cause: 'c', action: 'a' }

test('a report with a good query is read', () => assert.deepEqual(readReport(lines('connected', false), config).items, []))
test('no access to the data fails the job', () => {
  assert.throws(() => readReport(lines('needs-auth', false), config), /needs-auth/)
  assert.throws(() => readReport(lines('connected', true), config), /worked/)
})
test('only a finding with no existing issue is new', () => {
  const b = marker('telemetry', 'commit.caret')
  assert.equal(plan('telemetry', [item], [])[0].isNew, true)
  assert.equal(plan('telemetry', [{ ...item, existing_issue: 7 }], [{ number: 7, state: 'CLOSED', body: '' }])[0].existing, 7)
  assert.equal(plan('telemetry', [item], [{ number: 3, state: 'OPEN', body: b }])[0].existing, 3)
  assert.equal(plan('telemetry', [item], [{ number: 3, state: 'CLOSED', body: b }])[0].isNew, true)
  assert.equal(plan('telemetry', [{ ...item, existing_issue: 99999 }], [])[0].isNew, true)
  assert.deepEqual(plan('telemetry', [item, item], []).map(p => p.isNew), [true, false])
})
test('the public text has no ID, private link, mention or key', () => {
  const s = cleanPublic('@bob 526AE006 8282e5b16f5da41e8d881ce88bb442e9 526AE006-05D7-4ABA-8508-C081AFB1D1CE https://ui.honeycomb.io/x https://github.com/johnib/mathtype-revival/issues/6 d52a7d6 0.3.2 PagesHost.swift:620')
  assert.equal(s, '@\u200bbob [removed] [removed] [removed] [removed] https://github.com/johnib/mathtype-revival/issues/6 d52a7d6 0.3.2 PagesHost.swift:620')
  assert.ok(!body('telemetry', { ...item, evidence: 'install 526AE006' }).includes('526AE006'))
  assert.throws(() => clean('sk-ant-oat01-abc'))
})
