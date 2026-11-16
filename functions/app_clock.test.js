/**
 * Tests for app_clock.js. Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {applyClock, appNowMs} = require("./app_clock");

const REAL = Date.UTC(2026, 10, 13, 8, 0, 0);
const DAY = 24 * 60 * 60 * 1000;

test("no setting or network mode means real time", () => {
  assert.equal(applyClock(null, REAL), REAL);
  assert.equal(applyClock(undefined, REAL), REAL);
  assert.equal(applyClock({mode: "network"}, REAL), REAL);
  assert.equal(applyClock({mode: "network", offsetMs: 5 * DAY}, REAL), REAL);
});

test("a running custom clock shifts real time by the offset", () => {
  assert.equal(applyClock({mode: "custom", offsetMs: 3 * DAY}, REAL),
      REAL + 3 * DAY);
  assert.equal(applyClock({mode: "custom", offsetMs: -DAY}, REAL), REAL - DAY);
  assert.equal(applyClock({mode: "custom"}, REAL), REAL);
});

test("a frozen custom clock ignores real time", () => {
  const frozenAtMs = Date.UTC(2027, 0, 1);

  assert.equal(
      applyClock({mode: "custom", offsetMs: DAY, frozenAtMs}, REAL),
      frozenAtMs,
  );
  assert.equal(
      applyClock({mode: "custom", frozenAtMs}, REAL + DAY),
      frozenAtMs,
  );
});

test("appNowMs reads the document and converts the given instant", async () => {
  const db = {
    doc: (path) => {
      assert.equal(path, "system/appClock");

      return {
        get: async () => ({
          exists: true,
          data: () => ({mode: "custom", offsetMs: 2 * DAY}),
        }),
      };
    },
  };

  assert.equal(await appNowMs(db, REAL), REAL + 2 * DAY);
});

test("appNowMs with no document or a failed read is real time", async () => {
  const missing = {doc: () => ({get: async () => ({exists: false})})};
  const broken = {doc: () => ({get: async () => {
    throw new Error("unavailable");
  }})};

  assert.equal(await appNowMs(missing, REAL), REAL);
  assert.equal(await appNowMs(broken, REAL), REAL);
});
