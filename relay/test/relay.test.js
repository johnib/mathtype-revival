// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Unit tests for the report relay (#371). No network: GitHub is a fake `fetch`.
import { test } from "node:test";
import assert from "node:assert/strict";
import { handle, MAX_BODY, buildIssue, fence } from "../src/relay.js";

const INSTALL = "8F14E45F-CEEA-467F-A0E6-35B1B6E5C2A1";

function report(over = {}) {
  return {
    schema: 1,
    id: "0B6B1A0E-6A43-4E6C-9C44-0A3D2D9E6F10",
    installID: INSTALL,
    createdAt: "2026-12-21T10:00:00Z",
    whatHappened: "Cmd+E did nothing\nin Pages",
    email: "someone@example.com",
    appVersion: "0.1.0",
    build: "401",
    macOS: "27.3.0",
    pagesVersion: "16.0",
    lastError: "MTR-401",
    diagnostics: "## diagnostics\n- App: 0.1.0",
    ...over,
  };
}

function post(body, headers = {}) {
  const text = typeof body === "string" ? body : JSON.stringify(body);
  return new Request("https://relay.example/report", {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: text,
  });
}

/** A fake GitHub that records the calls and answers with issue `number`. */
function fakeGitHub(number = 42, status = 201) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url: String(url), init, body: JSON.parse(init.body) });
    return new Response(JSON.stringify({ number, html_url: "https://github.com/x/y/issues/" + number }), { status });
  };
  return { calls, fetch };
}

function limiter(allow = true) {
  const keys = [];
  return { keys, limit: async ({ key }) => (keys.push(key), { success: allow }) };
}

function env(over = {}) {
  return { GITHUB_TOKEN: "dummy-token", GITHUB_REPO: "owner/repo", REPORT_LIMITER: limiter(), ...over };
}

test("a good report files one issue and returns only its number", async () => {
  const gh = fakeGitHub(42);
  const res = await handle(post(report()), env(), { fetch: gh.fetch });
  assert.equal(res.status, 201);
  assert.deepEqual(await res.json(), { number: 42 });
  assert.equal(gh.calls.length, 1);
  const c = gh.calls[0];
  assert.equal(c.url, "https://api.github.com/repos/owner/repo/issues");
  assert.equal(c.init.method, "POST");
  assert.equal(c.init.headers.Authorization, "Bearer dummy-token");
  assert.deepEqual(c.body.labels, ["bug", "from-app"]);
  assert.equal(c.body.title, "Report: Cmd+E did nothing");
  assert.match(c.body.body, /Cmd\+E did nothing\nin Pages/);
  assert.match(c.body.body, /0\.1\.0 \(401\)/);
  assert.match(c.body.body, /MTR-401/);
});

test("the email and the install ID are never published", async () => {
  const gh = fakeGitHub();
  await handle(post(report()), env(), { fetch: gh.fetch });
  const published = JSON.stringify(gh.calls[0].body);
  assert.ok(!published.includes("someone@example.com"));
  assert.ok(!published.includes(INSTALL));
});

test("the email is kept privately when a CONTACTS store is bound", async () => {
  const gh = fakeGitHub(7);
  const kept = [];
  const CONTACTS = { put: async (k, v, o) => kept.push([k, v, o.expirationTtl > 0]) };
  await handle(post(report()), env({ CONTACTS }), { fetch: gh.fetch });
  assert.deepEqual(kept, [["report:7", "someone@example.com", true]]);
});

test("fields outside the schema are dropped", async () => {
  const gh = fakeGitHub();
  const res = await handle(post(report({ injected: "EVIL-FIELD", labels: ["security"] })), env(), { fetch: gh.fetch });
  assert.equal(res.status, 201);
  const sent = gh.calls[0].body;
  assert.ok(!JSON.stringify(sent).includes("EVIL-FIELD"));
  assert.deepEqual(sent.labels, ["bug", "from-app"]);
});

test("user text cannot mention people, link issues or break out of its block", async () => {
  const gh = fakeGitHub();
  const sneaky = "hi @someone see #1\n```\n**bold** @other";
  await handle(post(report({ whatHappened: sneaky, diagnostics: "````\n@x" })), env(), { fetch: gh.fetch });
  const body = gh.calls[0].body.body;
  // Every user text sits in a code fence longer than any backtick run in it.
  assert.ok(body.includes("````\n" + sneaky + "\n````"), body);
  assert.ok(body.includes("`````\n````\n@x\n`````"), body);
  assert.equal(fence("no ticks"), "```");
  assert.ok(!gh.calls[0].body.title.includes("@"));
});

test("bad requests are refused and GitHub is not called", async () => {
  const cases = [
    [new Request("https://relay.example/report", { method: "GET" }), 405],
    [new Request("https://relay.example/other", { method: "POST", body: "{}" }), 404],
    [post("not json"), 400],
    [post(report({ schema: 2 })), 400],
    [post(report({ installID: "nope" })), 400],
    [post(report({ whatHappened: 5 })), 400],
    [post(report({ whatHappened: "x".repeat(5001) })), 400],
    [post(report({ diagnostics: "x".repeat(40_001) })), 400],
    [post("x".repeat(MAX_BODY + 1)), 413],
  ];
  for (const [req, status] of cases) {
    const gh = fakeGitHub();
    const res = await handle(req, env(), { fetch: gh.fetch });
    assert.equal(res.status, status, req.url + " " + req.method);
    assert.equal(gh.calls.length, 0);
  }
});

test("too many reports from one install are refused with 429", async () => {
  const gh = fakeGitHub();
  const lim = limiter(false);
  const res = await handle(post(report()), env({ REPORT_LIMITER: lim }), { fetch: gh.fetch });
  assert.equal(res.status, 429);
  assert.ok(res.headers.get("retry-after"));
  assert.deepEqual(lim.keys, [INSTALL]);
  assert.equal(gh.calls.length, 0);
});

test("a GitHub failure or a missing token is a retryable error, never a 2xx", async () => {
  const gh = fakeGitHub(1, 500);
  assert.equal((await handle(post(report()), env(), { fetch: gh.fetch })).status, 502);
  const none = fakeGitHub();
  assert.equal((await handle(post(report()), env({ GITHUB_TOKEN: "" }), { fetch: none.fetch })).status, 503);
  assert.equal(none.calls.length, 0);
});

test("the title is one short line", () => {
  const { title } = buildIssue({ ...report(), whatHappened: "a".repeat(300) });
  assert.ok(title.length <= 90);
  assert.equal(buildIssue({ ...report(), whatHappened: "  " }).title, "Report from the app");
});
