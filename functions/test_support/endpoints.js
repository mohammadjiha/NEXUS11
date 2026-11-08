// Shared by the functions tests: loads a feature module the way the Firebase
// CLI does and describes each exported function by its trigger, so a test can
// check that a module still deploys the same functions after code moves.

process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-nexus";

function triggerOf(fn) {
  const ep = fn && fn.__endpoint;
  if (!ep) return typeof fn;
  if (ep.callableTrigger) return "callable";
  if (ep.httpsTrigger) return "https";
  if (ep.scheduleTrigger) {
    const s = ep.scheduleTrigger;
    return `schedule ${s.schedule}${s.timeZone ? " " + s.timeZone : ""}`;
  }
  if (ep.eventTrigger) {
    const e = ep.eventTrigger;
    const where = (e.eventFilters && (e.eventFilters.resource || e.eventFilters.document)) ||
      (e.eventFilterPathPatterns && e.eventFilterPathPatterns.document) || "";
    const kind = e.eventType.split("/").pop();
    return `${kind} ${where.replace(/^projects\/[^/]+\/databases\/[^/]+\/documents\//, "")}`.trim();
  }
  return "unknown";
}

/** Every exported function of [mod], by name, as its trigger. */
function triggersOf(mod) {
  const out = {};
  for (const k of Object.keys(mod).sort()) out[k] = triggerOf(mod[k]);
  return out;
}

module.exports = { triggerOf, triggersOf };

/**
 * Asserts that calling the callable [fn] with [data] as [context] fails with
 * the HttpsError [code]. Only for refusals that happen before any Firestore
 * or Auth call: the tests run with no emulator and no credentials.
 */
async function refuses(fn, data, context, code) {
  const assert = require("node:assert/strict");
  await assert.rejects(
    Promise.resolve().then(() => fn.run(data, context)),
    (e) => {
      assert.equal(e.code, code, `expected ${code}, got ${e.code}: ${e.message}`);
      return true;
    },
  );
}

/** A signed-in caller with no claims. */
const signedIn = (uid = "u1", token = {}) => ({ auth: { uid, token } });

module.exports.refuses = refuses;
module.exports.signedIn = signedIn;
