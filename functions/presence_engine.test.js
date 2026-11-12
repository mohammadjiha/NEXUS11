// node --test presence_engine.test.js
// The attendance rules, scenario by scenario (the numbered list in the
// request). Times are minutes from 08:00 on Saturday 2026-11-14, Amman.
const test = require("node:test");
const assert = require("node:assert/strict");
const E = require("./presence_engine");

const TZ = "Asia/Amman";
const DAY = "2026-11-14"; // a Saturday
const T0 = E.localToUtc(DAY, "08:00", TZ);
const at = (min) => T0 + min * 60000;
const S = E.sanitizeSettings({});
const R = 150;

const IN = { distance: 20, accuracy: 12 };
const OUT = { distance: 420, accuracy: 12 };

/// Samples every `every` minutes from `from` to `to` inclusive.
function span(from, to, where, every = 5) {
  const out = [];
  for (let m = from; m <= to; m += every) out.push({ t: at(m), ...where });
  return out;
}

/// Runs a timeline and returns the final state and every closed/open session.
function sim(role, samples, endMin, settings = S) {
  const r = E.run(E.initialState(role), samples, at(endMin), R, settings);
  const sessions = [];
  for (const ev of r.events) {
    if (ev.type === "session_closed") sessions.push(ev.session);
  }
  if (r.state.session) sessions.push(r.state.session);
  return { ...r, sessions };
}

const mins = (ms) => Math.round(ms / 60000);

test("defaults are the requested ones and settings are clamped", () => {
  assert.equal(S.coachEntryConfirmMin, 10);
  assert.equal(S.coachExitGraceMin, 60);
  assert.equal(S.playerConfirmMin, 30);
  const s = E.sanitizeSettings({ coachExitGraceMin: 9999, playerConfirmMin: "45", breakPolicy: "x", timezone: "Nowhere/X" });
  assert.equal(s.coachExitGraceMin, 240);
  assert.equal(s.playerConfirmMin, 45);
  assert.equal(s.breakPolicy, "unpaid");
  assert.equal(s.timezone, "Asia/Amman");
});

test("classify: accuracy, buffer ring and mock locations", () => {
  assert.equal(E.classify({ distance: 140, accuracy: 10 }, R, S), "in");
  assert.equal(E.classify({ distance: 170, accuracy: 30 }, R, S), "in"); // error circle reaches in
  assert.equal(E.classify({ distance: 170, accuracy: 5 }, R, S), "boundary"); // inside the 25 m ring
  assert.equal(E.classify({ distance: 400, accuracy: 10 }, R, S), "out");
  assert.equal(E.classify({ distance: 400, accuracy: 300 }, R, S), "unknown"); // too rough
  assert.equal(E.classify({ distance: 20, accuracy: 10, mock: true }, R, S), "unknown");
  assert.equal(E.classify({ kind: "unavailable" }, R, S), "unavailable");
});

test("1. coach confirmed after 10 min, stays ~6 h, leaves: exit time is when he left, not the confirmation", () => {
  const r = sim("coach", [...span(-5, 360, IN), ...span(362, 380, OUT, 2)], 440);
  assert.equal(r.sessions.length, 1);
  const s = r.sessions[0];
  assert.equal(s.entryDetectedAt, at(-5)); // 7:55
  assert.equal(s.entryConfirmedAt, at(5)); // 8:05
  assert.equal(s.exitDetectedAt, at(362)); // first reading outside
  assert.equal(s.exitConfirmedAt, at(362 + 60)); // after the grace
  assert.equal(s.status, "closed");
  assert.equal(r.state.phase, E.PHASES.OUTSIDE);
  const p = E.presenceIn([s], at(-600), at(600), at(440));
  assert.equal(mins(p.presence), 367);
});

test("2. coach inside 3 minutes then leaves: no attendance", () => {
  const r = sim("coach", [{ t: at(0), ...IN }, { t: at(3), ...IN }, ...span(4, 12, OUT, 2)], 120);
  assert.equal(r.sessions.length, 0);
  assert.equal(r.state.phase, E.PHASES.OUTSIDE);
});

for (const [n, away] of [[3, 15], [4, 50]]) {
  test(`${n}. coach out ${away} min and back within the grace: same session, time away is a break`, () => {
    const r = sim("coach", [
      ...span(0, 300, IN),
      ...span(302, 302 + away - 2, OUT, 2),
      ...span(302 + away, 480, IN),
    ], 480);
    assert.equal(r.sessions.length, 1);
    const s = r.sessions[0];
    assert.equal(s.status, "open");
    assert.equal(s.breaks.length, 1);
    assert.equal(s.breaks[0].from, at(302));
    assert.equal(s.breaks[0].to, at(302 + away));
    const p = E.presenceIn([s], at(-60), at(600), at(480));
    assert.equal(mins(p.breaks), away);
    assert.equal(mins(p.presence), 480 - away);
  });
}

test("5. coach out 90 min: the first period closes at the exit, the return is a new period", () => {
  const r = sim("coach", [
    ...span(0, 300, IN),
    ...span(302, 390, OUT, 4),
    ...span(392, 480, IN),
  ], 480);
  assert.equal(r.sessions.length, 2);
  assert.equal(r.sessions[0].exitDetectedAt, at(302));
  assert.equal(r.sessions[0].exitConfirmedAt, at(362));
  assert.equal(r.sessions[1].entryDetectedAt, at(392));
  assert.equal(r.sessions[1].entryConfirmedAt, at(402));
});

const twoShifts = { schedule: { 6: [{ start: "08:00", end: "12:00" }, { start: "16:00", end: "20:00" }] } };

test("6. two shifts in one day: both periods shown, total presence summed", () => {
  const r = sim("coach", [
    ...span(-5, 240, IN), ...span(242, 250, OUT, 2),
    ...span(475, 720, IN), ...span(722, 730, OUT, 2),
  ], 800);
  assert.equal(r.sessions.length, 2);
  const day = E.summarizeDay({
    dateKey: DAY, shifts: E.shiftsOn(twoShifts, DAY, TZ), prevShifts: [],
    sessions: r.sessions, settings: S, now: at(800),
  });
  assert.equal(day.shifts.length, 2);
  assert.deepEqual(day.shifts.map((s) => s.status), ["present", "present"]);
  assert.equal(day.periods.length, 2);
  assert.equal(day.presenceMin, (242 + 5) + (722 - 475));
  assert.equal(day.inShiftMin, 240 + 240);
  assert.equal(day.status, "present");
});

const nine2five = { schedule: { 6: [{ start: "08:00", end: "16:00" }] } };
const daySummary = (sessions, now, extra = {}) => E.summarizeDay({
  dateKey: DAY, shifts: E.shiftsOn(nine2five, DAY, TZ), prevShifts: [],
  sessions, settings: S, now: at(now), ...extra,
});

test("7. late arrival is counted from the shift start, past the grace", () => {
  const r = sim("coach", [...span(25, 480, IN), ...span(482, 490, OUT, 2)], 560);
  const d = daySummary(r.sessions, 560);
  assert.equal(d.lateMin, 25);
  assert.equal(d.shifts[0].status, "late");
  // Within the grace (10 min) is on time.
  const ok = sim("coach", [...span(8, 480, IN), ...span(482, 490, OUT, 2)], 560);
  assert.equal(daySummary(ok.sessions, 560).lateMin, 0);
});

test("8. arriving early: not late, the early minutes are outside the shift", () => {
  const r = sim("coach", [...span(-30, 480, IN), ...span(482, 490, OUT, 2)], 560);
  const d = daySummary(r.sessions, 560);
  assert.equal(d.lateMin, 0);
  assert.equal(d.shifts[0].status, "present");
  assert.equal(d.outsideShiftMin, 32); // 30 before + 2 until the exit reading
});

test("9. leaving before the end: early leave from the real exit time", () => {
  const r = sim("coach", [...span(0, 358, IN, 2), ...span(360, 370, OUT, 2)], 480);
  const d = daySummary(r.sessions, 480);
  assert.equal(d.earlyLeaveMin, 120);
  assert.equal(d.status, "left_early");
});

test("10. staying after the end: presence is not approved overtime unless approved", () => {
  const r = sim("coach", [...span(0, 540, IN), ...span(542, 550, OUT, 2)], 700);
  const d = daySummary(r.sessions, 700);
  assert.equal(d.outsideShiftMin, 62);
  assert.equal(d.overtimeCandidateMin, 62);
  assert.equal(d.overtimeCountedMin, 0);
  assert.equal(d.creditedMin, 480);
  const approved = daySummary(r.sessions, 700, { approvedOvertimeMin: 30 });
  assert.equal(approved.overtimeCountedMin, 30);
  assert.equal(approved.creditedMin, 510);
});

test("11. player inside 30 min: attendance confirmed (one session)", () => {
  const r = sim("player", [...span(0, 30, IN), ...span(32, 40, OUT, 2)], 120);
  assert.equal(r.sessions.length, 1);
  assert.equal(r.sessions[0].entryConfirmedAt, at(30));
});

test("12. player inside 15 min: nothing recorded", () => {
  const r = sim("player", [...span(0, 15, IN), ...span(17, 25, OUT, 2)], 120);
  assert.equal(r.sessions.length, 0);
});

test("13. player in and out several times: visits are not added together", () => {
  const r = sim("player", [
    ...span(0, 20, IN), ...span(22, 30, OUT, 2), // 20 min, out
    ...span(40, 60, IN), ...span(62, 70, OUT, 2), // 20 min, out
    ...span(80, 115, IN), // 35 min: confirmed at 80 + 30
  ], 130);
  assert.equal(r.sessions.length, 1);
  assert.equal(r.sessions[0].entryDetectedAt, at(80));
  assert.equal(r.sessions[0].entryConfirmedAt, at(110));
});

test("14. GPS bouncing outside for single readings never exits", () => {
  const samples = [];
  for (let m = 0; m <= 240; m += 2) {
    // every 6th reading jumps outside, the next one is back inside
    samples.push({ t: at(m), ...(m % 12 === 6 ? OUT : IN) });
  }
  // and rough readings far away are ignored
  samples.push({ t: at(241), distance: 900, accuracy: 400 });
  const r = sim("coach", samples, 245);
  assert.equal(r.sessions.length, 1);
  assert.equal(r.sessions[0].breaks.length, 0);
  assert.equal(r.state.phase, E.PHASES.INSIDE);
});

test("15. no internet: samples sent late give the same result, marked as phone time", () => {
  const live = sim("coach", span(0, 120, IN), 120);
  const late = span(0, 120, IN).map((s) => ({ ...s, delayed: s.t > at(30) }));
  const r = sim("coach", late, 120);
  assert.equal(r.sessions[0].entryDetectedAt, live.sessions[0].entryDetectedAt);
  assert.equal(r.sessions[0].delayed, true);
});

test("16. app closed / phone restarted: silence is 'location unverified', not an exit", () => {
  let r = sim("coach", span(0, 60, IN), 200);
  assert.equal(r.state.phase, E.PHASES.UNVERIFIED);
  assert.equal(r.sessions[0].status, "open");
  // The phone comes back inside: same session, the gap is kept as unverified.
  r = E.run(r.state, span(200, 240, IN), at(240), R, S);
  assert.equal(r.state.phase, E.PHASES.INSIDE);
  assert.deepEqual(r.state.session.unverified, [{ from: at(60), to: at(200) }]);
  const p = E.presenceIn([r.state.session], at(-60), at(300), at(240));
  assert.equal(mins(p.unverified), 140);
});

test("17. location switched off mid-shift: unverified, never an absence or an exit", () => {
  const r = sim("coach", [...span(0, 100, IN), { t: at(101), kind: "unavailable" }], 300);
  assert.equal(r.state.phase, E.PHASES.UNVERIFIED);
  assert.equal(r.sessions.length, 1);
  assert.equal(r.sessions[0].exitDetectedAt, null);
  // After 12 hours it is closed as unverified, with no invented exit time.
  const later = E.tick(r.state, at(101 + 12 * 60), S);
  assert.equal(later.events[0].type, "session_closed");
  assert.equal(later.events[0].session.status, "unverified");
  assert.equal(later.events[0].session.exitDetectedAt, null);
});

test("20. the same entry reported twice changes nothing", () => {
  const once = E.run(E.initialState("coach"), span(0, 20, IN), at(20), R, S);
  const twice = E.run(once.state, span(0, 20, IN), at(20), R, S);
  assert.equal(twice.accepted, 0);
  assert.deepEqual(twice.state, once.state);
  assert.equal(twice.events.length, 0);
});

test("21. a shift past midnight belongs to the day it starts", () => {
  const night = { schedule: { 6: [{ start: "22:00", end: "06:00" }] } };
  const sh = E.shiftsOn(night, DAY, TZ);
  assert.equal(sh.length, 1);
  assert.equal(sh[0].overnight, true);
  assert.equal(sh[0].end - sh[0].start, 8 * 3600000);
  // 21:55 → 06:05 next morning
  const r = sim("coach", [...span(835, 1325, IN), ...span(1327, 1335, OUT, 2)], 1420);
  const d = E.summarizeDay({ dateKey: DAY, shifts: sh, prevShifts: [], sessions: r.sessions, settings: S, now: at(1420) });
  assert.equal(d.shifts[0].status, "present");
  assert.equal(d.inShiftMin, 480);
  assert.equal(d.lateMin, 0);
  // The next day starts after that shift, so nothing is counted twice.
  const next = E.addDays(DAY, 1);
  const w = E.dayWindow(next, [], sh, TZ);
  assert.equal(w.from, sh[0].end);
});

test("22. signals arriving late after a long gap: exit is estimated from the last time seen inside", () => {
  const r = sim("coach", [
    ...span(0, 120, IN),
    // nothing for 3 h, then a burst of old readings from outside
    ...span(300, 306, OUT, 2).map((s) => ({ ...s, delayed: true })),
  ], 310);
  assert.equal(r.sessions.length, 1);
  const s = r.sessions[0];
  assert.equal(s.exitDetectedAt, at(120)); // last seen inside, not 300
  assert.equal(s.exitEstimated, true);
  assert.deepEqual(s.unverified, [{ from: at(120), to: at(300) }]);
  assert.equal(s.status, "closed"); // 120 + 60 grace < 300
});

test("absent and not-yet are told apart by the shift times", () => {
  assert.equal(daySummary([], -60).status, "not_yet");
  assert.equal(daySummary([], 60).status, "not_arrived");
  assert.equal(daySummary([], 500).status, "absent");
  const off = E.summarizeDay({ dateKey: "2026-11-16", shifts: E.shiftsOn(nine2five, "2026-11-16", TZ), prevShifts: [], sessions: [], settings: S, now: at(0) });
  assert.equal(off.status, "day_off"); // Monday: no shift
});

test("paid break policy credits time away inside the shift", () => {
  const r = sim("coach", [...span(0, 200, IN), ...span(202, 230, OUT, 2), ...span(232, 470, IN), ...span(472, 480, OUT, 2)], 600);
  const unpaid = daySummary(r.sessions, 600);
  const paid = E.summarizeDay({
    dateKey: DAY, shifts: E.shiftsOn(nine2five, DAY, TZ), prevShifts: [], sessions: r.sessions,
    settings: E.sanitizeSettings({ breakPolicy: "paid" }), now: at(600),
  });
  assert.equal(unpaid.breakMin, 30);
  assert.equal(paid.creditedMin - unpaid.creditedMin, 30);
});

test("an admin correction is applied on top of the original times", () => {
  const r = sim("coach", [...span(25, 480, IN), ...span(482, 490, OUT, 2)], 560);
  const corrected = [{ ...r.sessions[0], corrections: { entryDetectedAt: { value: at(0) } } }];
  assert.equal(daySummary(corrected, 560).lateMin, 0);
  assert.equal(r.sessions[0].entryDetectedAt, at(25)); // original untouched
  const voided = [{ ...r.sessions[0], corrections: { void: { value: true } } }];
  assert.equal(daySummary(voided, 560).status, "absent");
});

test("time zone helpers", () => {
  assert.equal(E.localDateKey(E.localToUtc("2026-11-14", "23:30", TZ), TZ), "2026-11-14");
  assert.equal(E.weekdayOf("2026-11-14"), 6);
  assert.equal(E.tzOffsetMin(T0, TZ), 180);
  // Older single-shift format still reads.
  assert.equal(E.shiftsOn({ start: "08:00", end: "16:00", days: [6] }, DAY, TZ).length, 1);
  assert.equal(E.shiftsOn({ start: "08:00", end: "16:00", days: [1] }, DAY, TZ).length, 0);
});
