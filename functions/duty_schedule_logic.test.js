/**
 * Tests for duty_schedule_logic.js. Run with: node --test
 *
 * 2026-11-09 is a Monday. Times are Philippine wall-clock (UTC+8); `at`
 * turns them into the real instant that evaluateDuty receives.
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  evaluateDuty,
  normalizeException,
  normalizeShift,
  parseClockMinutes,
  parseDateKey,
  planDutyUpdate,
  todayKey,
} = require("./duty_schedule_logic");

const at = (date, time) =>
  parseDateKey(date) + parseClockMinutes(time) * 60000 - 8 * 60 * 60000;

const shift = (over = {}) => normalizeShift({
  ownerType: "team",
  ownerID: "teamA",
  daysOfWeek: [1, 2, 3, 4, 5],
  startTime: "20:00",
  endTime: "08:00",
  ...over,
});

const exception = (over) => normalizeException({
  ownerType: "team",
  ownerID: "teamA",
  ...over,
});

const check = (nowMs, over = {}) => evaluateDuty({
  nowMs,
  responderId: "maria",
  teamId: "teamA",
  shifts: [shift()],
  exceptions: [],
  ...over,
});

test("weekly pattern: night shift, midnight, end time", () => {
  assert.equal(check(at("2026-11-09", "21:00")).reason, "scheduled");
  assert.equal(check(at("2026-11-10", "07:59")).onDuty, true);
  assert.equal(check(at("2026-11-10", "08:00")).onDuty, false);
  assert.equal(check(at("2026-11-09", "19:59")).onDuty, false);
  assert.equal(check(at("2026-11-09", "20:00")).onDuty, true);
});

test("weekly pattern: Friday runs into Saturday, Saturday is not a day", () => {
  assert.equal(check(at("2026-11-14", "03:00")).onDuty, true);
  assert.equal(check(at("2026-11-14", "22:00")).onDuty, false);
  assert.equal(check(at("2026-11-15", "03:00")).onDuty, false);
});

test("weekly pattern: day shift and 24-hour shift", () => {
  const day = [shift({startTime: "08:00", endTime: "16:00"})];

  assert.equal(check(at("2026-11-09", "12:00"), {shifts: day}).onDuty, true);
  assert.equal(check(at("2026-11-09", "16:00"), {shifts: day}).onDuty, false);

  const full = [
    shift({startTime: "08:00", endTime: "08:00", daysOfWeek: [1]}),
  ];

  assert.equal(check(at("2026-11-09", "08:00"), {shifts: full}).onDuty, true);
  assert.equal(check(at("2026-11-10", "07:59"), {shifts: full}).onDuty, true);
  assert.equal(check(at("2026-11-10", "08:00"), {shifts: full}).onDuty, false);
});

test("weekly pattern: effective range limits by start date", () => {
  const s = [
    shift({effectiveFrom: "2026-11-10", effectiveUntil: "2026-11-12"}),
  ];

  assert.equal(check(at("2026-11-09", "21:00"), {shifts: s}).onDuty, false);
  assert.equal(check(at("2026-11-10", "21:00"), {shifts: s}).onDuty, true);
  assert.equal(check(at("2026-11-12", "21:00"), {shifts: s}).onDuty, true);
  assert.equal(check(at("2026-11-13", "21:00"), {shifts: s}).onDuty, false);
});

test("instants are read in Philippine time, not UTC", () => {
  assert.equal(check(Date.UTC(2026, 10, 9, 13)).onDuty, true);
  assert.equal(check(Date.UTC(2026, 10, 9, 11)).onDuty, false);
});

test("ownership: no team, other team, personal, combined", () => {
  assert.equal(check(at("2026-11-09", "21:00"), {teamId: ""}).onDuty, false);
  assert.equal(
      check(at("2026-11-09", "21:00"), {shifts: [shift({ownerID: "teamB"})]})
          .onDuty,
      false,
  );

  const mine = [shift({ownerType: "responder", ownerID: "maria"})];

  assert.equal(
      check(at("2026-11-09", "21:00"), {shifts: mine, teamId: ""}).onDuty,
      true,
  );
  assert.equal(
      check(at("2026-11-09", "21:00"), {
        shifts: mine,
        teamId: "",
        responderId: "jose",
      }).onDuty,
      false,
  );
});

test("leave removes the whole night shift that starts that day", () => {
  const exceptions = [exception({
    ownerType: "responder",
    ownerID: "maria",
    type: "leave",
    date: "2026-11-09",
  })];

  const before = check(at("2026-11-09", "21:00"), {exceptions});
  const after = check(at("2026-11-10", "03:00"), {exceptions});

  assert.deepEqual([before.onDuty, before.reason], [false, "onLeave"]);
  assert.deepEqual([after.onDuty, after.reason], [false, "onLeave"]);
  assert.equal(check(at("2026-11-10", "21:00"), {exceptions}).onDuty, true);
  assert.equal(
      check(at("2026-11-09", "21:00"), {exceptions, responderId: "jose"})
          .onDuty,
      true,
  );
});

test("team leave takes the whole team off", () => {
  const exceptions = [exception({type: "leave", date: "2026-11-09"})];

  assert.equal(check(at("2026-11-09", "21:00"), {exceptions}).onDuty, false);
});

test("extra adds a window on a day with no shift", () => {
  const exceptions = [exception({
    type: "extra",
    date: "2026-11-14",
    startTime: "08:00",
    endTime: "16:00",
  })];

  const inside = check(at("2026-11-14", "10:00"), {exceptions});

  assert.deepEqual([inside.onDuty, inside.reason], [true, "extra"]);
  assert.equal(check(at("2026-11-14", "16:00"), {exceptions}).onDuty, false);
});

test("overtime extends a shift, never shortens it", () => {
  const longer = [exception({type: "overtime", date: "2026-11-09",
    endTime: "10:00"})];

  assert.equal(
      check(at("2026-11-10", "07:00"), {exceptions: longer}).reason,
      "scheduled",
  );
  assert.equal(
      check(at("2026-11-10", "09:00"), {exceptions: longer}).reason,
      "overtime",
  );
  assert.equal(
      check(at("2026-11-10", "10:00"), {exceptions: longer}).onDuty,
      false,
  );

  const shorter = [exception({type: "overtime", date: "2026-11-09",
    endTime: "22:00"})];

  assert.equal(
      check(at("2026-11-10", "07:00"), {exceptions: shorter}).onDuty,
      true,
  );
});

test("a swap: the giver is off, the cover is on", () => {
  const exceptions = [
    exception({type: "swap", date: "2026-11-09", ownerID: "teamA"}),
    exception({
      type: "extra",
      date: "2026-11-09",
      ownerID: "teamB",
      startTime: "20:00",
      endTime: "08:00",
    }),
  ];

  const giver = check(at("2026-11-09", "21:00"), {exceptions});
  const cover = check(at("2026-11-09", "21:00"), {
    exceptions,
    shifts: [shift({ownerID: "teamB", daysOfWeek: [3]})],
    teamId: "teamB",
    responderId: "jose",
  });

  assert.equal(giver.onDuty, false);
  assert.deepEqual([cover.onDuty, cover.reason], [true, "extra"]);
});

test("malformed documents are skipped, not guessed", () => {
  assert.equal(shift({daysOfWeek: []}), null);
  assert.equal(shift({startTime: "2000"}), null);
  assert.equal(shift({ownerType: "nope"}), null);
  assert.equal(exception({type: "extra", date: "2026-11-09"}), null);
  assert.equal(exception({type: "leave", date: "2026-02-31"}), null);
  assert.equal(parseDateKey("2026-12-25") !== null, true);
  assert.equal(todayKey(Date.UTC(2026, 10, 9, 17)), "2026-11-10");
});

// ---------------------------------------------------------------------------
// planDutyUpdate: what gets written to the responder
// ---------------------------------------------------------------------------

const free = {isActive: true, isAvailable: true, currentReportID: ""};
const onIncident = {
  isActive: true,
  isAvailable: false,
  currentReportID: "RPT-1",
};

test("no schedule, never managed: untouched", () => {
  assert.equal(planDutyUpdate(free, false, false), null);
  assert.equal(planDutyUpdate({...free, isOnDuty: false}, false, false), null);
});

test("no schedule left: put back on duty and release the schedule", () => {
  const plan = planDutyUpdate(
      {...free, isOnDuty: false, scheduledOnDuty: false}, false, false);

  assert.deepEqual(plan.set, {isOnDuty: true});
  assert.equal(plan.scheduledOnDuty, null);
});

test("first run: records the state, switches only when it differs", () => {
  const inShift = planDutyUpdate(free, true, true);

  assert.deepEqual(inShift.set, {});
  assert.equal(inShift.scheduledOnDuty, true);

  const offShift = planDutyUpdate(free, false, true);

  assert.deepEqual(offShift.set, {isOnDuty: false});
  assert.equal(offShift.scheduledOnDuty, false);
});

test("shift ends: off duty, and shift starts: on duty", () => {
  const ended = planDutyUpdate({...free, scheduledOnDuty: true}, false, true);

  assert.deepEqual(ended.set, {isOnDuty: false});
  assert.equal(ended.reason, "shift-ended");

  const started = planDutyUpdate(
      {...free, isOnDuty: false, scheduledOnDuty: false}, true, true);

  assert.deepEqual(started.set, {isOnDuty: true});
  assert.equal(started.reason, "shift-started");
});

test("a manual switch is kept until the schedule changes", () => {
  // Switched off by a dispatcher mid-shift: nothing to undo.
  assert.equal(
      planDutyUpdate({...free, isOnDuty: false, scheduledOnDuty: true},
          true, true),
      null,
  );
  // Switched on by a dispatcher between shifts: stays on.
  assert.equal(
      planDutyUpdate({...free, isOnDuty: true, scheduledOnDuty: false},
          false, true),
      null,
  );
});

test("going off duty waits for the incident to end", () => {
  const data = {...onIncident, isOnDuty: true, scheduledOnDuty: true};

  assert.equal(planDutyUpdate(data, false, true), null);

  // The same responder, released: now it applies.
  const released = {...data, isAvailable: true, currentReportID: ""};
  const plan = planDutyUpdate(released, false, true);

  assert.deepEqual(plan.set, {isOnDuty: false});
  assert.equal(plan.scheduledOnDuty, false);
});

test("coming on duty also frees a pre-split switch-off, never an incident",
    () => {
      const legacy = {
        isActive: true,
        isAvailable: false,
        currentReportID: "",
        isOnDuty: false,
        scheduledOnDuty: false,
      };

      assert.deepEqual(
          planDutyUpdate(legacy, true, true).set,
          {isOnDuty: true, isAvailable: true},
      );

      const busy = {...onIncident, isOnDuty: false, scheduledOnDuty: false};

      assert.deepEqual(planDutyUpdate(busy, true, true).set, {isOnDuty: true});
    });

test("partners and no-login profiles are managed like any other", () => {
  const partner = {...free, accountType: "partner", isDummy: true};

  assert.deepEqual(planDutyUpdate(partner, false, true).set, {isOnDuty: false});
  assert.deepEqual(
      planDutyUpdate({...free, canLogin: false}, false, true).set,
      {isOnDuty: false},
  );
});

test("deactivated accounts are never managed", () => {
  assert.equal(planDutyUpdate({...free, isActive: false}, true, true), null);
});

// ---------------------------------------------------------------------------
// Rotating cycle: on duty 1 day, then 3 days off (a 4-day cycle)
// ---------------------------------------------------------------------------

// A day shift 08:00-20:00 whose cycle day 1 is the given date.
const cycleShift = (ownerID, startDate, over = {}) => normalizeShift({
  ownerType: "team",
  ownerID,
  pattern: "cycle",
  cycleLengthDays: 4,
  cycleWorkDays: [1],
  cycleStartDate: startDate,
  startTime: "08:00",
  endTime: "20:00",
  ...over,
});

const onAt = (shifts, date, time, teamId) => evaluateDuty({
  nowMs: at(date, time),
  responderId: "maria",
  teamId,
  shifts,
  exceptions: [],
}).onDuty;

test("cycle: on day 1, off for the next three, then back on", () => {
  const shifts = [cycleShift("team1", "2026-11-09")];
  const on = ["2026-11-09", "2026-11-13", "2026-11-17", "2026-11-21"];

  for (let d = 9; d <= 22; d++) {
    const date = `2026-11-${String(d).padStart(2, "0")}`;

    assert.equal(onAt(shifts, date, "12:00", "team1"), on.includes(date), date);
  }
});

test("cycle: the weekday drifts from week to week", () => {
  const shifts = [cycleShift("team1", "2026-11-09")];

  // Mondays: on the 9th, off the 16th. Fridays: on the 13th, off the 20th.
  assert.equal(onAt(shifts, "2026-11-09", "12:00", "team1"), true);
  assert.equal(onAt(shifts, "2026-11-16", "12:00", "team1"), false);
  assert.equal(onAt(shifts, "2026-11-13", "12:00", "team1"), true);
  assert.equal(onAt(shifts, "2026-11-20", "12:00", "team1"), false);
});

test("cycle: four staggered teams cover every day exactly once", () => {
  const shifts = [
    cycleShift("team1", "2026-11-09"),
    cycleShift("team2", "2026-11-10"),
    cycleShift("team3", "2026-11-11"),
    cycleShift("team4", "2026-11-12"),
  ];

  for (let d = 12; d <= 30; d++) {
    const date = `2026-11-${String(d).padStart(2, "0")}`;
    const working = ["team1", "team2", "team3", "team4"].filter(
        (team) => onAt(shifts, date, "12:00", team));

    assert.equal(working.length, 1, `${date}: ${working}`);
  }
});

test("cycle: never runs before its start date", () => {
  const shifts = [cycleShift("team1", "2026-11-13")];

  assert.equal(onAt(shifts, "2026-11-09", "12:00", "team1"), false);
  assert.equal(onAt(shifts, "2026-11-13", "12:00", "team1"), true);
});

test("cycle: a night shift carries past midnight like a weekly one", () => {
  const shifts = [
    cycleShift("team1", "2026-11-09", {startTime: "20:00", endTime: "08:00"}),
  ];

  assert.equal(onAt(shifts, "2026-11-09", "22:00", "team1"), true);
  assert.equal(onAt(shifts, "2026-11-10", "07:00", "team1"), true);
  assert.equal(onAt(shifts, "2026-11-10", "09:00", "team1"), false);
  assert.equal(onAt(shifts, "2026-11-10", "22:00", "team1"), false);
});

test("cycle: 2 on, 2 off and the effective range", () => {
  const shifts = [
    cycleShift("team1", "2026-11-09", {
      cycleWorkDays: [1, 2],
      effectiveUntil: "2026-11-17",
    }),
  ];

  const results = ["09", "10", "11", "12", "13", "14", "15", "16", "17", "18"]
      .map((d) => onAt(shifts, `2026-11-${d}`, "12:00", "team1"));

  assert.deepEqual(results, [
    true, true, false, false, true, true, false, false, true, false,
  ]);
});

test("cycle: leave removes just that day's shift", () => {
  const shifts = [cycleShift("team1", "2026-11-09")];
  const exceptions = [exception({
    ownerID: "team1",
    type: "leave",
    date: "2026-11-13",
  })];

  const now = (date) => evaluateDuty({
    nowMs: at(date, "12:00"),
    responderId: "maria",
    teamId: "team1",
    shifts,
    exceptions,
  }).onDuty;

  assert.equal(now("2026-11-13"), false);
  assert.equal(now("2026-11-17"), true);
});

test("cycle: invalid cycles and unknown patterns are skipped", () => {
  assert.equal(cycleShift("team1", "2026-11-09", {cycleLengthDays: 1}), null);
  assert.equal(cycleShift("team1", "2026-11-09", {cycleLengthDays: 32}), null);
  assert.equal(cycleShift("team1", "2026-11-09", {cycleWorkDays: []}), null);
  assert.equal(cycleShift("team1", "2026-11-09", {cycleWorkDays: [9]}), null);
  assert.equal(cycleShift("team1", "2026-02-31"), null);
  assert.equal(cycleShift("team1", "2026-11-09", {pattern: "monthly"}), null);
  // No pattern = weekly, as before cycles existed.
  assert.notEqual(shift({pattern: undefined}), null);
});

test("team member locked by the team function counts as on a case", () => {
  // isAvailable: false with no currentReportID looks like a manual switch-off
  // unless the caller says they are on an open team case.
  const locked = {isActive: true, isAvailable: false, currentReportID: ""};

  // Shift ends mid-case: stay on duty, nothing changes.
  assert.equal(
      planDutyUpdate({...locked, scheduledOnDuty: true}, false, true, true),
      null);

  // Shift starts mid-case: the lock is NOT cleared.
  const started = planDutyUpdate(
      {...locked, isOnDuty: false, scheduledOnDuty: false}, true, true, true);

  assert.deepEqual(started.set, {isOnDuty: true});

  // Without the flag the old behaviour (a stale lock is freed) is unchanged.
  const stale = planDutyUpdate(
      {...locked, isOnDuty: false, scheduledOnDuty: false}, true, true);

  assert.deepEqual(stale.set, {isOnDuty: true, isAvailable: true});
});
