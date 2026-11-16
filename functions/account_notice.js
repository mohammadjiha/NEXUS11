// Cloud Functions: the reminder emails of notices.js. Loaded by index.js.

const functions = require("firebase-functions");
const { MAIL_SECRETS } = require("./mailer");
const { getAuth } = require("firebase-admin/auth");
const { dropStaleStoredPassword, notifyAccount } = require("./notices");

// The caller's IP, and a rough place when Google's front end tells it.
function whereFrom(context) {
  const req = context.rawRequest || {};
  const h = req.headers || {};
  const ip = String(h["x-forwarded-for"] || req.ip || "").split(",")[0].trim();
  const place = [h["x-appengine-city"], h["x-appengine-region"], h["x-appengine-country"]]
    .map((v) => String(v || "").trim())
    .filter((v) => v && v !== "?" && v.toLowerCase() !== "zz")
    .join(", ");
  return { ip, place };
}

// The kinds the app may ask for; the staff one is sent by the server only.
const APP_KINDS = new Set(["signed_in", "password_changed"]);

// The app calls this after a sign-in finishes and after the user changes
// their own password.
exports.sendAccountNotice = functions
  .runWith({ timeoutSeconds: 20, secrets: MAIL_SECRETS })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const kind = data && data.kind;
    if (!APP_KINDS.has(kind)) {
      throw new functions.https.HttpsError("invalid-argument", "Unknown notice.");
    }
    const uid = context.auth.uid;
    // Every sign-in and password change also clears a staff-set password the
    // staff screens would otherwise keep showing after it stopped working.
    try {
      await dropStaleStoredPassword(uid, await getAuth().getUser(uid));
    } catch (e) {
      functions.logger.warn("sendAccountNotice: stored password check", e.message);
    }
    let sent = false;
    try {
      sent = await notifyAccount(uid, kind, {
        device: data.device,
        method: kind === "signed_in" ? data.method : undefined,
        ...whereFrom(context),
      });
    } catch (e) {
      functions.logger.error("sendAccountNotice failed", kind, e.message);
    }
    return { sent };
  });

// The app calls this right after an email + password sign-in, before the
// router decides where the account goes. A password reset through the
// emailed link happens on Firebase's page, where no code of ours runs, so
// this is where the copies the app keeps next to the password catch up with
// it: the stale staff-set password and the temporary-password flag (which
// would otherwise send the user to /change_password to replace the password
// they had just chosen). Answers whether anything was cleared.
exports.syncMyPasswordState = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    return { cleared: await dropStaleStoredPassword(uid, await getAuth().getUser(uid)) };
  });
