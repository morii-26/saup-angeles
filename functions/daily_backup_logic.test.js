/**
 * Tests for daily_backup_logic.js. Run with: node --test
 *
 * `at` turns a Philippine wall-clock time (UTC+8) into the real instant the
 * functions receive.
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  BACKUP_HOUR,
  KEEP_DAILY,
  RETRY_AFTER_MS,
  RUNNING_STALE_MS,
  appHour,
  decideRun,
  pickExpired,
} = require("./daily_backup_logic");

const at = (date, time) => Date.parse(`${date}T${time}:00+08:00`);

const decide = (status, appNowMs, realNowMs = appNowMs) =>
  decideRun({status, appNowMs, realNowMs});

test("the backup hour is 12:00 AM", () => {
  assert.equal(BACKUP_HOUR, 0);
  assert.equal(appHour(at("2026-11-10", "00:00")), 0);
  assert.equal(appHour(at("2026-11-09", "23:59")), 23);
});

test("the first check after midnight takes the new day's backup", () => {
  const status = {lastSuccessDate: "2026-11-09", lastStatus: "success"};

  // 23:00 on the 9th: today's (the 9th) is already done.
  const before = decide(status, at("2026-11-09", "23:00"));
  assert.equal(before.run, false);
  assert.equal(before.reason, "done_today");

  // 00:00 on the 10th: a new date, so the backup is due.
  const midnight = decide(status, at("2026-11-10", "00:00"));
  assert.equal(midnight.run, true);
  assert.equal(midnight.dateKey, "2026-11-10");
});

test("once done for the app date, later hours skip", () => {
  const status = {lastSuccessDate: "2026-11-10", lastStatus: "success"};

  for (const time of ["00:30", "09:00", "15:00", "23:59"]) {
    const r = decide(status, at("2026-11-10", time));
    assert.equal(r.run, false, time);
    assert.equal(r.reason, "done_today", time);
  }
});

test("a scope that never had a backup is due at the next check", () => {
  assert.equal(decide(null, at("2026-11-10", "15:00")).run, true);
  assert.equal(decide({}, at("2026-11-10", "04:00")).run, true);
});

test("a custom clock moved to a new date makes a backup due", () => {
  // The real time stays the same; the app clock jumped three days ahead.
  const real = at("2026-11-09", "10:00");
  const app = at("2026-11-12", "10:00");
  const status = {lastSuccessDate: "2026-11-09"};

  assert.equal(decide(status, app, real).run, true);
});

test("a custom clock moved back is also due for that date", () => {
  const status = {lastSuccessDate: "2026-11-09"};

  assert.equal(decide(status, at("2026-11-01", "09:00")).run, true);
});

test("a frozen custom clock backs up once, not every hour", () => {
  const frozen = at("2026-11-10", "09:00");
  const status = {lastSuccessDate: "2026-11-10"};

  assert.equal(decide(status, frozen, frozen + 5 * 3600 * 1000).run, false);
});

test("a run in progress blocks another, until it is stale", () => {
  const now = at("2026-11-10", "00:00");
  const fresh = {runningSince: {toMillis: () => now - 60 * 1000}};
  const stale = {runningSince: {toMillis: () => now - RUNNING_STALE_MS - 1}};

  assert.equal(decide(fresh, now).reason, "running");
  assert.equal(decide(stale, now).run, true);
});

test("a failed midnight run is retried by a later hourly check", () => {
  const midnight = at("2026-11-10", "00:00");
  const status = {
    lastSuccessDate: "2026-11-09",
    lastStatus: "failed",
    lastAttemptAt: {toMillis: () => midnight},
  };

  // Right after the failure: wait.
  assert.equal(decide(status, midnight + 5 * 60 * 1000).reason, "retry_wait");

  // The 01:00 check retries it.
  const retry = decide(status, at("2026-11-10", "01:00"));
  assert.equal(retry.run, true);
  assert.ok(at("2026-11-10", "01:00") - midnight >= RETRY_AFTER_MS);
});

test("unreadable status fields never block a backup", () => {
  const r = decide({
    runningSince: "yesterday",
    lastAttemptAt: {},
    lastStatus: "failed",
  }, at("2026-11-10", "04:00"));
  assert.equal(r.run, true);
});

test("pickExpired keeps the newest and never guesses", () => {
  const records = [
    {id: "a", createdAtMs: 1},
    {id: "b", createdAtMs: 5},
    {id: "c", createdAtMs: 3},
    {id: "d", createdAtMs: null},
    {id: "e", createdAtMs: 4},
  ];

  assert.deepEqual(pickExpired(records, 2), ["c", "a"]);
  assert.deepEqual(pickExpired(records, 10), []);
  assert.equal(KEEP_DAILY, 14);
});
