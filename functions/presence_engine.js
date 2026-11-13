// Presence engine: the rules that turn location samples into attendance.
//
// Pure functions only, with no Firebase and no clock of its own, so every rule
// can be tested with plain numbers (presence_engine.test.js). The Cloud
// Functions in attendance.js load a member's state, feed it samples and the
// server's time, and save what comes out. No AI and no learning: each
// decision is one of the rules below.
//
// A SAMPLE is what the phone measured at one moment: the distance to the
// gym's centre and the GPS accuracy, never the coordinates themselves.
// classify() turns it into one of
//   in        clearly inside the circle
//   out       clearly outside the circle plus a buffer
//   boundary  in the buffer ring between the two — changes nothing
//   unknown   too inaccurate, or a mock location — changes nothing
//   unavailable  location switched off or permission withdrawn
//
// PHASES
//   Outside            not at the gym (also after a confirmed exit)
//   EntryPending       inside, waiting for the stay to be confirmed
//   Inside             a confirmed presence period (a SESSION) is open
//   ExitPending        left the circle; the session stays open for the grace
//   LocationUnverified a session is open but samples stopped or location is off
//
// RULES
//   • Entry: the first `in` sample starts EntryPending. Only a later `in`
//     sample at least `entryConfirmMin` after it confirms the entry — the
//     clock passing is never proof on its own. A stable exit before that
//     discards it (a 3-minute visit is not attendance).
//   • Stable exit: one `out` reading is not enough. It takes at least
//     `exitSamples` `out` samples in a row spanning `exitDebounceMin`, with no
//     `in` between. GPS bouncing in and out within seconds never exits.
//   • Exit grace: a stable exit opens ExitPending. An `in` sample within
//     `exitGraceMin` resumes the SAME session, and the time away is kept as a
//     break (not counted as presence). With no return by then the exit is
//     confirmed: its time is when they left, and the confirmation time is
//     stored separately.
//   • No samples for `staleMin` while Inside: LocationUnverified. Never
//     turned into an exit or an absence by itself; when samples return the
//     session resumes (or exits, with the exit marked as estimated). After
//     `unverifiedCloseHours` the session is closed as unverified, without
//     inventing an exit time.

const PHASES = Object.freeze({
  OUTSIDE: "Outside",
  ENTRY_PENDING: "EntryPending",
  INSIDE: "Inside",
  EXIT_PENDING: "ExitPending",
  UNVERIFIED: "LocationUnverified",
});

/// Club settings and their defaults. Every number can be changed by the
/// club's owner (gyms/{gymId}.attendanceSettings); sanitizeSettings keeps
/// each within sane bounds.
const DEFAULT_SETTINGS = Object.freeze({
  coachEntryConfirmMin: 10,
  coachExitGraceMin: 60,
  playerConfirmMin: 30,
  playerExitGraceMin: 10,
  lateGraceMin: 10,
  exitBufferM: 25,
  maxAccuracyM: 80,
  exitDebounceMin: 2,
  exitSamples: 2,
  staleMin: 30,
  unverifiedCloseHours: 12,
  breakPolicy: "unpaid", // unpaid | paid
  overtimePolicy: "approved_only", // approved_only | count_all
  timezone: "Asia/Amman",
});

const BOUNDS = {
  coachEntryConfirmMin: [1, 60],
  coachExitGraceMin: [5, 240],
  playerConfirmMin: [5, 180],
  playerExitGraceMin: [1, 60],
  lateGraceMin: [0, 120],
  exitBufferM: [0, 200],
  maxAccuracyM: [20, 500],
  exitDebounceMin: [0, 30],
  exitSamples: [1, 10],
  staleMin: [5, 240],
  unverifiedCloseHours: [1, 48],
};

function sanitizeSettings(raw) {
  const s = { ...DEFAULT_SETTINGS };
  const r = raw && typeof raw === "object" ? raw : {};
  for (const [k, [lo, hi]] of Object.entries(BOUNDS)) {
    const v = Number(r[k]);
    if (Number.isFinite(v)) s[k] = Math.min(hi, Math.max(lo, Math.round(v)));
  }
  if (r.breakPolicy === "paid" || r.breakPolicy === "unpaid") s.breakPolicy = r.breakPolicy;
  if (r.overtimePolicy === "approved_only" || r.overtimePolicy === "count_all") {
    s.overtimePolicy = r.overtimePolicy;
  }
  if (typeof r.timezone === "string" && _validTz(r.timezone)) s.timezone = r.timezone;
  return s;
}

function _validTz(tz) {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return true;
  } catch (_) {
    return false;
  }
}

/// Minutes to confirm an entry and the exit grace, by role.
function roleTimings(role, s) {
  const coach = role === "coach";
  return {
    confirmMs: (coach ? s.coachEntryConfirmMin : s.playerConfirmMin) * 60000,
    graceMs: (coach ? s.coachExitGraceMin : s.playerExitGraceMin) * 60000,
  };
}

/// in | out | boundary | unknown | unavailable
function classify(sample, radius, s) {
  if (!sample || sample.kind === "unavailable") return "unavailable";
  if (sample.mock === true) return "unknown";
  const d = sample.distance;
  const acc = sample.accuracy;
  if (!Number.isFinite(d) || d < 0) return "unknown";
  if (!Number.isFinite(acc) || acc < 0 || acc > s.maxAccuracyM) return "unknown";
  const r = Number(radius) > 0 ? Number(radius) : 150;
  // Inside: the reading's own error circle reaches the gym's circle, with the
  // slack capped so a very rough fix cannot pull someone in from far away.
  if (d <= r + Math.min(acc, 50)) return "in";
  // Outside only when even the near edge of the error circle is beyond the
  // circle plus the buffer ring.
  if (d - acc > r + s.exitBufferM) return "out";
  return "boundary";
}

function initialState(role) {
  return {
    role,
    phase: PHASES.OUTSIDE,
    lastSampleAt: null,
    lastInAt: null,
    entryAt: null,
    outFirstAt: null,
    outCount: 0,
    unverifiedSince: null,
    session: null,
  };
}

function _newSession(state, entryAt, confirmedAt, accuracy) {
  return {
    id: `${entryAt}`,
    role: state.role,
    entryDetectedAt: entryAt,
    entryConfirmedAt: confirmedAt,
    exitDetectedAt: null,
    exitConfirmedAt: null,
    lastSeenInsideAt: confirmedAt,
    exitEstimated: false,
    breaks: [],
    unverified: [],
    accuracyAtEntry: accuracy,
    accuracyAtExit: null,
    delayed: false,
    status: "open", // open | closed | unverified
  };
}

/// Moves time forward to [now] with no new sample: confirms a pending exit
/// whose grace ran out, flags missing samples. Returns { state, events }.
function tick(prev, now, s) {
  const state = _clone(prev);
  const events = [];
  const { graceMs } = roleTimings(state.role, s);
  const staleMs = s.staleMin * 60000;

  if (state.phase === PHASES.EXIT_PENDING && state.session) {
    const exitAt = state.session.exitDetectedAt;
    if (now - exitAt >= graceMs) {
      state.session.exitConfirmedAt = exitAt + graceMs;
      state.session.status = "closed";
      events.push({ type: "session_closed", session: state.session });
      state.session = null;
      state.phase = PHASES.OUTSIDE;
      state.outFirstAt = null;
      state.outCount = 0;
    }
  } else if (state.phase === PHASES.INSIDE && state.lastSampleAt != null &&
             now - state.lastSampleAt >= staleMs) {
    state.phase = PHASES.UNVERIFIED;
    state.unverifiedSince = state.lastSampleAt;
    events.push({ type: "unverified", since: state.lastSampleAt });
  } else if (state.phase === PHASES.ENTRY_PENDING && state.lastSampleAt != null &&
             now - state.lastSampleAt >= staleMs) {
    // Not enough evidence to confirm: drop it rather than guess.
    state.phase = PHASES.OUTSIDE;
    state.entryAt = null;
  }

  if (state.phase === PHASES.UNVERIFIED && state.session &&
      now - (state.unverifiedSince ?? now) >= s.unverifiedCloseHours * 3600000) {
    state.session.unverified.push({ from: state.unverifiedSince, to: null });
    state.session.status = "unverified";
    events.push({ type: "session_closed", session: state.session });
    state.session = null;
    state.phase = PHASES.OUTSIDE;
    state.unverifiedSince = null;
  }
  return { state, events };
}

/// Applies one sample (already classified as `kind`) at time t.
/// Call tick(state, t) first so expired timers are settled in order.
function step(prev, t, kind, s, meta = {}) {
  let state = _clone(prev);
  const events = [];
  if (state.lastSampleAt != null && t <= state.lastSampleAt) {
    return { state, events, ignored: true }; // duplicate or out of order
  }
  if (kind !== "unavailable" && kind !== "unknown") state.lastSampleAt = t;
  const { confirmMs } = roleTimings(state.role, s);

  if (state.session && meta.delayed) state.session.delayed = true;

  // Resuming from LocationUnverified: close the gap first.
  if (state.phase === PHASES.UNVERIFIED && (kind === "in" || kind === "out")) {
    state.session.unverified.push({ from: state.unverifiedSince, to: t });
    state.unverifiedSince = null;
    if (kind === "in") {
      state.phase = PHASES.INSIDE;
    } else {
      // They are outside now; when they left inside the gap is unknown, so
      // the exit is the last moment they were seen inside, marked estimated.
      state.phase = PHASES.EXIT_PENDING;
      state.session.exitDetectedAt = state.session.lastSeenInsideAt;
      state.session.exitEstimated = true;
      state.session.accuracyAtExit = meta.accuracy ?? null;
      events.push({ type: "exit_pending", session: state.session });
      // The grace may already have run out during the gap.
      const r = tick(state, t, s);
      state = r.state;
      events.push(...r.events);
      return { state, events };
    }
  }

  switch (kind) {
    case "unavailable":
      if (state.session && state.phase !== PHASES.UNVERIFIED &&
          state.phase !== PHASES.EXIT_PENDING) {
        state.phase = PHASES.UNVERIFIED;
        state.unverifiedSince = t;
        events.push({ type: "unverified", since: t });
      } else if (state.phase === PHASES.ENTRY_PENDING) {
        state.phase = PHASES.OUTSIDE;
        state.entryAt = null;
      }
      break;

    case "in":
      state.outFirstAt = null;
      state.outCount = 0;
      state.lastInAt = t;
      if (state.phase === PHASES.OUTSIDE) {
        state.phase = PHASES.ENTRY_PENDING;
        state.entryAt = t;
      } else if (state.phase === PHASES.ENTRY_PENDING) {
        if (t - state.entryAt >= confirmMs) {
          state.session = _newSession(state, state.entryAt, t, meta.accuracy ?? null);
          state.session.delayed = !!meta.delayed;
          state.phase = PHASES.INSIDE;
          state.entryAt = null;
          events.push({ type: "session_opened", session: state.session });
        }
      } else if (state.phase === PHASES.INSIDE) {
        state.session.lastSeenInsideAt = t;
      } else if (state.phase === PHASES.EXIT_PENDING) {
        // Back within the grace: same session, the time away is a break.
        state.session.breaks.push({
          from: state.session.exitDetectedAt,
          to: t,
          estimated: state.session.exitEstimated,
        });
        state.session.exitDetectedAt = null;
        state.session.exitEstimated = false;
        state.session.accuracyAtExit = null;
        state.session.lastSeenInsideAt = t;
        state.phase = PHASES.INSIDE;
        events.push({ type: "returned", session: state.session });
      }
      break;

    case "out": {
      if (state.outFirstAt == null) {
        state.outFirstAt = t;
        state.outCount = 1;
      } else {
        state.outCount += 1;
      }
      const stable = state.outCount >= s.exitSamples &&
        t - state.outFirstAt >= s.exitDebounceMin * 60000;
      if (!stable) break;
      if (state.phase === PHASES.ENTRY_PENDING) {
        state.phase = PHASES.OUTSIDE;
        state.entryAt = null;
      } else if (state.phase === PHASES.INSIDE) {
        state.phase = PHASES.EXIT_PENDING;
        // The first reading that saw them out; if the last inside reading is
        // long before it, the exact moment is unknown: say so.
        state.session.exitDetectedAt = state.outFirstAt;
        state.session.exitEstimated =
          state.outFirstAt - state.session.lastSeenInsideAt > 10 * 60000;
        state.session.accuracyAtExit = meta.accuracy ?? null;
        events.push({ type: "exit_pending", session: state.session });
      }
      break;
    }

    default: // boundary / unknown: evidence of nothing
      break;
  }
  return { state, events };
}

/// Feeds a batch of samples (sorted by time) and then settles timers at
/// [now]. Duplicates (same id, or not later than the last sample) are
/// skipped. Returns { state, events, accepted }.
function run(prev, samples, now, radius, s) {
  let state = prev ? _clone(prev) : initialState("player");
  const events = [];
  let accepted = 0;
  const sorted = [...(samples || [])].sort((a, b) => a.t - b.t);
  for (const sm of sorted) {
    if (!Number.isFinite(sm.t) || sm.t > now) continue;
    let r = tick(state, sm.t, s);
    state = r.state;
    events.push(...r.events);
    const kind = classify(sm, radius, s);
    r = step(state, sm.t, kind, s, { accuracy: sm.accuracy, delayed: !!sm.delayed });
    if (r.ignored) continue;
    accepted += 1;
    state = r.state;
    events.push(...r.events);
  }
  const r = tick(state, now, s);
  return { state: r.state, events: [...events, ...r.events], accepted };
}

/// Presence of one session, in milliseconds: from entry to exit (or [now]
/// while open, or the last time seen inside when closed unverified), minus
/// breaks and unverified gaps. Uses the admin's corrections when present.
function sessionInterval(sess, now) {
  const c = sess.corrections || {};
  const start = c.entryDetectedAt?.value ?? sess.entryDetectedAt;
  let end = c.exitDetectedAt?.value ?? sess.exitDetectedAt;
  if (end == null) end = sess.status === "unverified" ? sess.lastSeenInsideAt : now;
  return { start, end: Math.max(start, end) };
}

function _overlap(a0, a1, b0, b1) {
  return Math.max(0, Math.min(a1, b1) - Math.max(a0, b0));
}

/// The time actually present in [from, to): session intervals minus breaks
/// and unverified gaps. breaksMs is the time away within the window.
function presenceIn(sessions, from, to, now) {
  let presence = 0;
  let breaks = 0;
  let unverified = 0;
  for (const s of sessions) {
    if (s.corrections?.void?.value === true) continue;
    const { start, end } = sessionInterval(s, now);
    const whole = _overlap(start, end, from, to);
    if (!whole) continue;
    let away = 0;
    for (const b of s.breaks || []) {
      const bt = _overlap(b.from, b.to ?? end, from, to);
      away += bt;
      breaks += bt;
    }
    for (const u of s.unverified || []) {
      const ut = _overlap(u.from, u.to ?? end, from, to);
      away += ut;
      unverified += ut;
    }
    presence += Math.max(0, whole - away);
  }
  return { presence, breaks, unverified };
}

// ── Time zones ─────────────────────────────────────────────────────────────

/// The UTC offset (minutes) of [tz] at instant [ms].
function tzOffsetMin(ms, tz) {
  const f = new Intl.DateTimeFormat("en-US", {
    timeZone: tz, hourCycle: "h23",
    year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit",
  });
  const p = Object.fromEntries(f.formatToParts(new Date(ms)).map((x) => [x.type, x.value]));
  const asUtc = Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute, +p.second);
  return Math.round((asUtc - Math.floor(ms / 1000) * 1000) / 60000);
}

/// "yyyy-MM-dd" of [ms] in [tz].
function localDateKey(ms, tz) {
  const d = new Date(ms + tzOffsetMin(ms, tz) * 60000);
  return d.toISOString().slice(0, 10);
}

/// The instant of local "HH:mm" on dateKey in [tz] (dayOffset adds days).
function localToUtc(dateKey, hhmm, tz, dayOffset = 0) {
  const [y, mo, d] = dateKey.split("-").map(Number);
  const [h, mi] = String(hhmm).split(":").map(Number);
  const guess = Date.UTC(y, mo - 1, d + dayOffset, h, mi);
  // Two passes settle the offset across a DST change.
  let ms = guess - tzOffsetMin(guess, tz) * 60000;
  ms = guess - tzOffsetMin(ms, tz) * 60000;
  return ms;
}

/// 1 = Monday … 7 = Sunday, for a dateKey.
function weekdayOf(dateKey) {
  const [y, m, d] = dateKey.split("-").map(Number);
  const w = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return w === 0 ? 7 : w;
}

function _addDays(dateKey, n) {
  const [y, m, d] = dateKey.split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

const _HHMM = /^([01]?\d|2[0-3]):[0-5]\d$/;

/// A coach's working periods on [dateKey], as instants. Reads the weekly
/// schedule { schedule: { "1": [{start,end}], … } } and the older single
/// shift { start, end, days }. An end before its start runs past midnight.
function shiftsOn(shiftDoc, dateKey, tz) {
  if (!shiftDoc) return [];
  const wd = String(weekdayOf(dateKey));
  let periods = [];
  if (shiftDoc.schedule && typeof shiftDoc.schedule === "object") {
    periods = Array.isArray(shiftDoc.schedule[wd]) ? shiftDoc.schedule[wd] : [];
  } else if (shiftDoc.start && shiftDoc.end) {
    const days = Array.isArray(shiftDoc.days) ? shiftDoc.days.map(Number) : [];
    if (days.length === 0 || days.includes(Number(wd))) {
      periods = [{ start: shiftDoc.start, end: shiftDoc.end }];
    }
  }
  return periods
    .filter((p) => p && _HHMM.test(p.start) && _HHMM.test(p.end))
    .map((p, i) => {
      const start = localToUtc(dateKey, p.start, tz);
      let end = localToUtc(dateKey, p.end, tz);
      const overnight = end <= start;
      if (overnight) end = localToUtc(dateKey, p.end, tz, 1);
      return { id: `${dateKey}#${i}`, startText: p.start, endText: p.end, start, end, overnight };
    })
    .sort((a, b) => a.start - b.start);
}

/// The window of time that belongs to [dateKey]'s attendance day: local
/// midnight to midnight, stretched to the end of a shift that runs past
/// midnight, and starting after the previous day's overnight shift.
function dayWindow(dateKey, shifts, prevShifts, tz) {
  let from = localToUtc(dateKey, "00:00", tz);
  let to = localToUtc(dateKey, "00:00", tz, 1);
  for (const sh of shifts) if (sh.end > to) to = sh.end;
  for (const sh of prevShifts || []) if (sh.end > from) from = sh.end;
  return { from, to };
}

/// One coach's day: what was scheduled, what happened, and how it counts.
/// All durations in minutes. `approvedOvertimeMin` comes from an admin
/// correction; nothing else in here is set by hand.
function summarizeDay({ dateKey, shifts, prevShifts, sessions, settings, now, approvedOvertimeMin = 0 }) {
  const s = settings;
  const tz = s.timezone;
  const win = dayWindow(dateKey, shifts, prevShifts, tz);
  const live = sessions.filter((x) => x.corrections?.void?.value !== true);
  const mins = (ms) => Math.round(ms / 60000);

  const total = presenceIn(live, win.from, win.to, now);
  let inShift = { presence: 0, breaks: 0, unverified: 0 };
  for (const sh of shifts) {
    const p = presenceIn(live, sh.start, sh.end, now);
    inShift = {
      presence: inShift.presence + p.presence,
      breaks: inShift.breaks + p.breaks,
      unverified: inShift.unverified + p.unverified,
    };
  }

  // Periods within the day window, in order.
  const periods = live
    .map((x) => ({ x, ...sessionInterval(x, now) }))
    .filter((p) => _overlap(p.start, p.end, win.from, win.to) > 0)
    .sort((a, b) => a.start - b.start);

  let lateMin = 0;
  let earlyLeaveMin = 0;
  const perShift = shifts.map((sh) => {
    // Sessions that touch the shift (arriving up to 3 h early counts).
    const touching = periods.filter((p) =>
      _overlap(p.start, p.end, sh.start - 3 * 3600000, sh.end) > 0);
    const arrived = touching.length ? touching[0].start : null;
    const lastP = touching.length ? touching[touching.length - 1] : null;
    let late = 0;
    if (arrived != null && arrived > sh.start + s.lateGraceMin * 60000) {
      late = mins(arrived - sh.start);
    }
    let early = 0;
    if (lastP && lastP.x.status !== "open" && lastP.x.exitDetectedAt != null &&
        lastP.end < sh.end) {
      early = mins(sh.end - lastP.end);
    }
    lateMin += late;
    earlyLeaveMin += early;
    let status;
    if (arrived == null) {
      status = now < sh.start + s.lateGraceMin * 60000 ? "not_yet"
        : now < sh.end ? "not_arrived" : "absent";
    } else if (lastP.x.status === "unverified" || touching.some((p) => (p.x.unverified || []).length)) {
      status = "unverified";
    } else if (early > 0) {
      status = "left_early";
    } else if (late > 0) {
      status = "late";
    } else {
      status = "present";
    }
    return {
      id: sh.id, start: sh.start, end: sh.end, startText: sh.startText, endText: sh.endText,
      overnight: sh.overnight, arrivedAt: arrived, lateMin: late, earlyLeaveMin: early, status,
    };
  });

  const presenceMin = mins(total.presence);
  const inShiftMin = mins(inShift.presence);
  const outsideShiftMin = Math.max(0, presenceMin - inShiftMin);
  const paidBreakMin = s.breakPolicy === "paid" ? mins(inShift.breaks) : 0;
  const overtimeCountedMin = s.overtimePolicy === "count_all"
    ? outsideShiftMin
    : Math.min(outsideShiftMin, Math.max(0, Math.round(approvedOvertimeMin)));

  let status;
  if (!shifts.length) status = periods.length ? "extra" : "day_off";
  else if (perShift.some((p) => p.status === "unverified")) status = "unverified";
  else if (perShift.every((p) => p.status === "absent")) status = "absent";
  else if (perShift.every((p) => p.status === "not_yet")) status = "not_yet";
  else if (perShift.some((p) => p.status === "left_early")) status = "left_early";
  else if (perShift.some((p) => p.status === "late")) status = "late";
  else if (perShift.some((p) => p.status === "not_arrived")) status = "not_arrived";
  else status = "present";

  return {
    dateKey,
    window: win,
    shifts: perShift,
    periods: periods.map((p) => ({
      sessionId: p.x.id, start: p.start, end: p.x.status === "open" ? null : p.end,
      open: p.x.status === "open", estimated: !!p.x.exitEstimated,
      breaks: (p.x.breaks || []).map((b) => ({ from: b.from, to: b.to ?? null })),
    })),
    firstInAt: periods.length ? periods[0].start : null,
    lastOutAt: periods.length && periods[periods.length - 1].x.status !== "open"
      ? periods[periods.length - 1].end : null,
    presenceMin,
    inShiftMin,
    outsideShiftMin,
    breakMin: mins(total.breaks),
    unverifiedMin: mins(total.unverified),
    lateMin,
    earlyLeaveMin,
    overtimeCandidateMin: outsideShiftMin,
    overtimeCountedMin,
    creditedMin: inShiftMin + paidBreakMin + overtimeCountedMin,
    status,
  };
}

function _clone(o) {
  return o == null ? o : JSON.parse(JSON.stringify(o));
}

module.exports = {
  PHASES,
  DEFAULT_SETTINGS,
  sanitizeSettings,
  roleTimings,
  classify,
  initialState,
  tick,
  step,
  run,
  sessionInterval,
  presenceIn,
  tzOffsetMin,
  localDateKey,
  localToUtc,
  weekdayOf,
  addDays: _addDays,
  shiftsOn,
  dayWindow,
  summarizeDay,
};
