// SPDX-License-Identifier: LicenseRef-MITNC-1.0
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { test } from 'node:test'
import { body, cleanPublic, idsIn, marker, plan, readReport } from './file-issues.mjs'

const config = { mcpServer: 'honeycomb', requiredTool: 'mcp__h__q', requiredInput: { environment_slug: 'mathtype-revival' }, dataPattern: 'rows_examined: [1-9]' }
const GOOD = { env: 'mathtype-revival', error: false, text: 'rows_examined: 12' }
const run = (calls, status = 'connected') => [
  { type: 'system', subtype: 'init', mcp_servers: [{ name: 'honeycomb', status }] },
  ...calls.flatMap((c, i) => [
    { type: 'assistant', message: { content: [{ type: 'tool_use', id: `${i}`, name: 'mcp__h__q', input: { environment_slug: c.env } }] } },
    { type: 'user', message: { content: [{ type: 'tool_result', tool_use_id: `${i}`, is_error: c.error, content: [{ type: 'text', text: c.text }] }] } }]),
  { type: 'result', is_error: false, structured_output: { items: [] } },
].map(r => JSON.stringify(r)).join('\n')
const item = { fingerprint: 'commit.caret', existing_issue: null, title: 't', severity: 'high', evidence: 'e', cause: 'c', action: 'a' }

test('a report with data is read', () => assert.deepEqual(readReport(run([GOOD]), config).items, []))
test('a job that could not read its data fails', () => {
  assert.throws(() => readReport(run([GOOD], 'needs-auth'), config), /needs-auth/)
  assert.throws(() => readReport(run([]), config), /gave data/)
  assert.throws(() => readReport(run([{ ...GOOD, text: 'rows_examined: 0' }]), config), /gave data/)
  const bad = { ...GOOD, error: true, text: 'rate limit' }
  assert.throws(() => readReport(run([GOOD, bad, bad]), config), /2 of 3 calls/)
  assert.deepEqual(readReport(run([GOOD, bad]), config).items, [])
})
test('a call to another environment files nothing', () => {
  assert.throws(() => readReport(run([GOOD, { ...GOOD, env: 'selfhosted' }]), config), /outside/)
  assert.deepEqual(readReport(run([{ ...GOOD, env: 'selfhosted', error: true }, GOOD]), config).items, [])
})
test('the guard blocks a call to another environment', () => {
  const guard = input => spawnSync('node', ['agents/guard.mjs'], { input, env: { ...process.env, AGENT: 'telemetry' } }).status
  const call = tool_input => JSON.stringify({ tool_name: 'mcp__honeycomb__run_query', tool_input })
  assert.equal(guard(call({ environment_slug: 'mathtype-revival' })), 0)
  assert.equal(guard(call({ environment_slug: 'selfhosted' })), 2)
  assert.equal(guard(call({})), 2)
  assert.equal(guard('not json'), 2)
})
test('only a finding with no existing issue is new', () => {
  const isNew = (i, issues) => plan('telemetry', [i], issues)[0].isNew
  const old = { number: 3, state: 'OPEN', stateReason: '', author: { login: 'app/github-actions' }, body: marker('telemetry', 'commit.caret') }
  assert.equal(isNew(item, []), true)
  assert.equal(isNew({ ...item, existing_issue: 3 }, [{ ...old, body: '' }]), false)
  assert.equal(isNew({ ...item, existing_issue: 99999 }, []), true)
  assert.equal(isNew(item, [old]), false)
  assert.equal(isNew(item, [{ ...old, state: 'CLOSED', stateReason: 'COMPLETED' }]), true)
  assert.equal(isNew(item, [{ ...old, state: 'CLOSED', stateReason: 'NOT_PLANNED' }]), false)
  assert.equal(isNew(item, [{ ...old, author: { login: 'stranger' } }]), true)
  assert.equal(isNew(item, [{ ...old, author: { login: 'johnib' } }]), true, 'a report from the app')
  assert.equal(isNew(item, [{ ...old, body: `quoted: ${old.body}` }]), true)
  assert.deepEqual(plan('telemetry', [item, item], []).map(p => p.isNew), [true, false])
})
test('the public text has no ID, private link, mention or key', () => {
  const ids = idsIn('"526AE006-05D7-4ABA-8508-C081AFB1D1CE" "12345678f5da41e8d881ce88bb442e9a"')
  for (const s of ['526AE006', '526AE00', '12345678', 'trace_8282e5b16f5da41e', '526AE006-05D7-4ABA-8508-C081AFB1D1CE',
    'https://ui.honeycomb.io/x', 'ui.honeycomb.io/team', 'www.evil-example.com', '//evil-example.com', 'https://github.com/johnib/other', '05D7-4ABA',
    'https://github.com/johnib/mathtype-revival/../../evil/phish']) {
    assert.match(cleanPublic(s, ids), /^(trace_)?\[removed\]$/, s)
  }
  const keep = 'd52a7d6 0.3.2 PagesHost.swift:620 5000 ms `a < b` https://github.com/johnib/mathtype-revival/issues/6'
  assert.equal(cleanPublic(keep, ids), keep)
  assert.ok(!cleanPublic('x12345678f5da41e8d881ce88bb442e9a', ids).includes('5da41e8'))
  for (const s of ['[a](https&#58;&#47;&#47;evil.example)', '[d](https:/\\/evil.example)', '![i](/evil/x.png)', '[b][c]', '[c]: /evil', '&#64;octocat', '&commat;octocat']) {
    assert.doesNotMatch(cleanPublic(s), /\][([:]|&(#|\w+;)/, s)
  }
  assert.doesNotMatch(cleanPublic('@bob <img src=x> <!-- agent'), /@bob|<img|<!--/)
  assert.ok(!body('telemetry', { ...item, evidence: 'install 526AE006' }, ids).includes('526AE006'))
  assert.throws(() => cleanPublic('sk-ant-oat01-abcdef'))
  assert.equal(cleanPublic('copy_ghs_x'), 'copy_ghs_x')
})
