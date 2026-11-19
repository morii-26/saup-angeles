/**
 * Tests for login_guard_logic.js. Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  POLICY,
  RESET_AFTER_MS,
  lockSeconds,
  retryAfterSeconds,
  longestWait,
  afterFailure,
  normalizeIdentifier,
  counterIds,
} = require("./login_guard_logic");

const NOW = Date.UTC(2026, 10, 19, 8, 0, 0);

test("no lock until the free tries are used up", () => {
  for (let n = 0; n < POLICY.pair.free; n++) {
    assert.equal(lockSeconds(n, POLICY.pair), 0);
  }
});

test("the 5th failure locks for 30 s, then the lock doubles to a cap", () => {
  const seconds = [5, 6, 7, 8, 9, 10, 11, 20].map(
      (n) => lockSeconds(n, POLICY.pair));

  assert.deepEqual(seconds, [30, 60, 120, 240, 480, 900, 900, 900]);
});

test("a huge failure count cannot overflow the lock", () => {
  assert.equal(lockSeconds(1e9, POLICY.pair), POLICY.pair.maxLockSeconds);
});

test("afterFailure counts up and locks at the threshold", () => {
  let state = null;

  for (let n = 1; n <= 4; n++) {
    state = afterFailure(state, "pair", NOW);
    assert.equal(state.failures, n);
    assert.equal(state.lockedUntilMs, 0);
  }

  state = afterFailure(state, "pair", NOW);

  assert.equal(state.failures, 5);
  assert.equal(state.lockedUntilMs, NOW + 30 * 1000);
});

test("identifier and ip scopes are more lenient than the pair", () => {
  let id = null;
  let ip = null;

  for (let n = 0; n < 14; n++) id = afterFailure(id, "identifier", NOW);
  for (let n = 0; n < 29; n++) ip = afterFailure(ip, "ip", NOW);

  assert.equal(id.lockedUntilMs, 0);
  assert.equal(ip.lockedUntilMs, 0);
  assert.ok(afterFailure(id, "identifier", NOW).lockedUntilMs > NOW);
  assert.ok(afterFailure(ip, "ip", NOW).lockedUntilMs > NOW);
});

test("a counter starts over after a quiet hour", () => {
  let state = null;

  for (let n = 0; n < 4; n++) state = afterFailure(state, "pair", NOW);

  const later = afterFailure(state, "pair", NOW + RESET_AFTER_MS + 1);

  assert.equal(later.failures, 1);
  assert.equal(later.lockedUntilMs, 0);
});

test("retryAfterSeconds rounds up and ends at the deadline", () => {
  const state = {lockedUntilMs: NOW + 1500};

  assert.equal(retryAfterSeconds(state, NOW), 2);
  assert.equal(retryAfterSeconds(state, NOW + 1500), 0);
  assert.equal(retryAfterSeconds(null, NOW), 0);
  assert.equal(retryAfterSeconds({}, NOW), 0);
});

test("the longest lock over all scopes wins", () => {
  const wait = longestWait({
    pair: {lockedUntilMs: NOW + 30000},
    identifier: {lockedUntilMs: NOW + 120000},
    ip: null,
  }, NOW);

  assert.equal(wait, 120);
  assert.equal(longestWait({}, NOW), 0);
});

test("identifiers are cleaned up, and junk is refused", () => {
  assert.equal(normalizeIdentifier("  Ana@Example.COM "), "ana@example.com");
  assert.equal(normalizeIdentifier(42), null);
  assert.equal(normalizeIdentifier("ab"), null);
  assert.equal(normalizeIdentifier("a".repeat(255)), null);
});

test("counter ids are stable, scoped and do not contain the identifier", () => {
  const a = counterIds("ana@example.com", "1.2.3.4");
  const b = counterIds("ana@example.com", "1.2.3.4");
  const other = counterIds("ana@example.com", "5.6.7.8");

  assert.deepEqual(a, b);
  assert.equal(a.identifier, other.identifier);
  assert.notEqual(a.pair, other.pair);
  assert.ok(!JSON.stringify(a).includes("ana"));
});

test("without an IP address only the identifier scope is used", () => {
  const ids = counterIds("ana@example.com", null);

  assert.deepEqual(Object.keys(ids), ["identifier"]);
});
