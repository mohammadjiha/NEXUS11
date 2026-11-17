// Per-installation delivery, with legacy token compatibility during rollout.
async function deliverPush(userRef, send, deleteField) {
  const user = await userRef.get();
  if (!user.exists) return "no_user";
  const route = await userRef.firestore.doc(`pushRouting/${userRef.id}`).get();
  const routing = route.data();
  const security = route.exists ? (await userRef.firestore.doc('config/security').get()).data() : null;
  const devices = route.exists ? {docs:[]} : await userRef.collection("pushDevices").get();
  const targets = new Map();
  const legacy = route.exists ? routing.token : user.data().fcmToken;
  if (typeof legacy === "string" && legacy) targets.set(legacy, []);
  for (const doc of devices.docs) {
    const token = doc.data().token;
    if (typeof token !== "string" || !token) continue;
    if (!targets.has(token)) targets.set(token, []);
    targets.get(token).push(doc.ref);
  }
  if (!targets.size) return "no_token";
  const outcomes = await Promise.all([...targets].map(async ([token, refs]) => {
    try {
      const {createHash} = require('node:crypto');
      const key = createHash('sha256').update(token).digest('hex');
      const owner = (await userRef.firestore.doc(`pushTokenOwners/${key}`).get()).data();
      if (route.exists && (!owner || owner.uid !== userRef.id || owner.installationId !== routing.installationId || owner.authTime !== routing.authTime)) return "no_token";
      if (owner) {
        const current = (await userRef.firestore.doc(`pushInstallations/${owner.installationId}`).get()).data();
        if (owner.uid !== userRef.id || !current || current.uid !== userRef.id || current.token !== token || current.revoked || current.authTime !== owner.authTime) return "no_token";
        if (security?.deviceLockEnabled === true && route.exists && routing.deviceId && user.data().boundDeviceId &&
            String(user.data().role).toLowerCase() === 'player' && routing.deviceId !== user.data().boundDeviceId) return "no_token";
      }
      await send(token);
      return "sent";
    } catch (error) {
      if (["messaging/registration-token-not-registered",
           "messaging/invalid-registration-token"].includes(error.code)) {
        // Compare before deleting: registration may have rotated during send.
        await userRef.firestore.runTransaction(async tx => {
          const currentUser = await tx.get(userRef);
          const currentRoute = await tx.get(userRef.firestore.doc(`pushRouting/${userRef.id}`));
          const currentDevices = await Promise.all(refs.map(ref => tx.get(ref)));
          currentDevices.forEach((snap, i) => {
            if (snap.exists && snap.data().token === token) tx.delete(refs[i]);
          });
          if (currentRoute.exists && currentRoute.data().token === token) {
            tx.set(userRef.firestore.doc(`pushRouting/${userRef.id}`), {...currentRoute.data(), token:null});
          }
          if (currentUser.exists && currentUser.data().fcmToken === token) {
            tx.update(userRef, {fcmToken: deleteField()});
          }
        });
        return "token_dead";
      }
      // Invalid payloads are not evidence that a registration token is dead.
      // Apple refused Firebase's credentials: no APNs key uploaded, or the
      // wrong key / team / bundle id. Every iPhone fails the same way.
      if (["messaging/third-party-auth-error",
           "messaging/invalid-apns-credentials"].includes(error.code)) {
        console.warn("[FCM] APNs refused:", error.code, error.message || "");
        return "apns_key";
      }
      console.warn("[FCM] send failed:", error.code || "unknown", error.message || "");
      return "failed";
    }
  }));
  if (outcomes.includes("sent")) return "sent";
  if (outcomes.includes("apns_key")) return "apns_key";
  if (outcomes.includes("failed")) return "failed";
  return outcomes.includes("token_dead") ? "token_dead" : "no_token";
}
module.exports = {deliverPush};
