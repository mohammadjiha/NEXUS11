// Per-installation delivery, with legacy token compatibility during rollout.
async function deliverPush(userRef, send, deleteField) {
  const user = await userRef.get();
  if (!user.exists) return "no_user";
  const devices = await userRef.collection("pushDevices").get();
  const targets = new Map();
  const legacy = user.data().fcmToken;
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
      await send(token);
      return "sent";
    } catch (error) {
      if (["messaging/registration-token-not-registered",
           "messaging/invalid-registration-token"].includes(error.code)) {
        // Compare before deleting: registration may have rotated during send.
        await userRef.firestore.runTransaction(async tx => {
          const currentUser = await tx.get(userRef);
          const currentDevices = await Promise.all(refs.map(ref => tx.get(ref)));
          currentDevices.forEach((snap, i) => {
            if (snap.exists && snap.data().token === token) tx.delete(refs[i]);
          });
          if (currentUser.exists && currentUser.data().fcmToken === token) {
            tx.update(userRef, {fcmToken: deleteField()});
          }
        });
        return "token_dead";
      }
      // Invalid payloads are not evidence that a registration token is dead.
      if (error.code === "messaging/third-party-auth-error") return "apns_key";
      console.warn("[FCM] send failed:", error.code || "unknown");
      return "failed";
    }
  }));
  if (outcomes.includes("sent")) return "sent";
  if (outcomes.includes("apns_key")) return "apns_key";
  if (outcomes.includes("failed")) return "failed";
  return "token_dead";
}
module.exports = {deliverPush};
