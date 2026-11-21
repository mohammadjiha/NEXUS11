// Throttle for the phone checks that run before sign-in (checkTrialPhone,
// checkVendorLoginPhone). They must answer without an account, so anyone can
// call them; without a limit they told a caller, number by number, which
// phones belong to a NEXUS member or a kitchen.
//
// Two windows of one hour each, counted in Firestore (phoneLookups/*, which
// no client can read or write):
//   - per number: the same number may be checked a few times (a typo, a
//     retry), not hundreds;
//   - overall: a ceiling on all checks together, so walking through many
//     different numbers runs out too. PHONE_LOOKUP_MAX_PER_HOUR in
//     functions/.env changes it.
//
// App Check: once the apps are registered in the Firebase console, set
// PHONE_LOOKUP_REQUIRE_APP_CHECK=on and calls without a valid App Check
// token (scripts, not the app) are refused outright. It is off by default
// because turning it on before registration would break these screens.

const functions = require("firebase-functions");
const { FieldValue } = require("firebase-admin/firestore");

const WINDOW_MS = 60 * 60 * 1000;
const PER_NUMBER = 10;
const OVERALL_DEFAULT = 1000;

function _overallMax(env = process.env) {
  const n = Number(env.PHONE_LOOKUP_MAX_PER_HOUR);
  return Number.isFinite(n) && n > 0 ? n : OVERALL_DEFAULT;
}

function requireAppCheckIfOn(context, env = process.env) {
  if (String(env.PHONE_LOOKUP_REQUIRE_APP_CHECK || "").toLowerCase() !== "on") return;
  if (!context || !context.app) {
    throw new functions.https.HttpsError("failed-precondition", "App Check required.");
  }
}

// The next count of a window, or a fresh window when the old one is over.
function _bump(data, now) {
  const start = data && data.windowStart && data.windowStart.toMillis
    ? data.windowStart.toMillis()
    : Number((data && data.windowStartMs) || 0);
  if (!start || now - start >= WINDOW_MS) return { count: 1, windowStartMs: now };
  return { count: Number(data.count || 0) + 1, windowStartMs: start };
}

/** True when this check may run; counts it either way. */
async function allowPhoneLookup(db, key, now = Date.now(), env = process.env) {
  const col = db.collection("phoneLookups");
  const numRef = col.doc("n_" + String(key).slice(0, 40));
  const allRef = col.doc("_overall");
  return db.runTransaction(async (tx) => {
    const [n, a] = await Promise.all([tx.get(numRef), tx.get(allRef)]);
    const nb = _bump(n.exists ? n.data() : null, now);
    const ab = _bump(a.exists ? a.data() : null, now);
    tx.set(numRef, { ...nb, updatedAt: FieldValue.serverTimestamp() });
    tx.set(allRef, { ...ab, updatedAt: FieldValue.serverTimestamp() });
    return nb.count <= PER_NUMBER && ab.count <= _overallMax(env);
  });
}

module.exports = { allowPhoneLookup, requireAppCheckIfOn, _bump, PER_NUMBER, WINDOW_MS };
