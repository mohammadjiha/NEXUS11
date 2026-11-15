// Cloud Functions: the reminder emails of notices.js. Loaded by index.js.

const functions = require("firebase-functions");
const { MAIL_SECRETS } = require("./mailer");
const { KINDS, notifyAccount } = require("./notices");

// The app calls this after a sign-in finishes and after the user changes
// their own password.
exports.sendAccountNotice = functions
  .runWith({ timeoutSeconds: 20, secrets: MAIL_SECRETS })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const kind = data && data.kind;
    if (!KINDS[kind]) {
      throw new functions.https.HttpsError("invalid-argument", "Unknown notice.");
    }
    let sent = false;
    try {
      sent = await notifyAccount(context.auth.uid, kind, { device: data.device });
    } catch (e) {
      functions.logger.error("sendAccountNotice failed", kind, e.message);
    }
    return { sent };
  });
