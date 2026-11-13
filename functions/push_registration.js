// Server-owned routing: one active installation per account, one account per installation.
const functions = require('firebase-functions');
const {getFirestore, FieldValue} = require('firebase-admin/firestore');
const {createHash} = require('node:crypto');
require('./shared');
const tokenKey = token => createHash('sha256').update(token).digest('hex');
function stale(existing, uid, installationId, authTime) {
  return existing && (existing.authTime > authTime ||
    (existing.authTime === authTime &&
      (existing.uid !== uid || existing.installationId !== installationId || existing.revoked)));
}
async function register(db, uid, authTime, data) {
  const {installationId, deviceId, operation} = data;
  let token = data.token;
  const user = db.doc(`users/${uid}`);
  const route = db.doc(`pushRouting/${uid}`);
  const installation = db.doc(`pushInstallations/${installationId}`);
  return db.runTransaction(async tx => {
    const [u, r, i, security] = await Promise.all([tx.get(user), tx.get(route), tx.get(installation), tx.get(db.doc('config/security'))]);
    if (!u.exists) return {saved:false, reason:'no_profile'};
    const prior = r.data(), owner = i.data();
    if (operation === 'remove') {
      // An old phone's logout must not remove the new phone's registration.
      if (prior?.installationId === installationId && prior.authTime === authTime) {
        tx.set(route, {...prior, token:null, revoked:prior.revoked || data.endingSession !== false});
        if (owner?.uid === uid && owner.authTime === authTime) {
          tx.set(installation, {...owner, token:null, revoked:prior.revoked || data.endingSession !== false});
        }
        tx.update(user, {fcmToken:FieldValue.delete()});
      }
      return {saved:true};
    }
    if (stale(prior, uid, installationId, authTime) || stale(owner, uid, installationId, authTime)) {
      return {saved:false, reason:'superseded_session'};
    }
    const profile = u.data();
    if (security.data()?.deviceLockEnabled === true && String(profile.role).toLowerCase() === 'player' && profile.boundDeviceId &&
        profile.boundDeviceId !== deviceId) return {saved:false, reason:'device_locked'};
    if (operation === 'claim') token = prior?.installationId === installationId && prior.authTime === authTime ? prior.token : null;
    const tokenRef = token ? db.doc(`pushTokenOwners/${tokenKey(token)}`) : null;
    const tokenOwner = tokenRef ? (await tx.get(tokenRef)).data() : null;
    if (stale(tokenOwner, uid, installationId, authTime)) return {saved:false, reason:'superseded_token'};
    const next = {uid, installationId, deviceId, authTime, token, revoked:false,
      updatedAt:FieldValue.serverTimestamp()};
    tx.set(route, next);
    tx.set(installation, next);
    if (tokenRef) tx.set(tokenRef, next);
    // Legacy reachability indicators; delivery never falls back for a migrated account.
    tx.update(user, {fcmToken:token || FieldValue.delete(), fcmTokenUpdatedAt:FieldValue.serverTimestamp()});
    return {saved:true};
  });
}
exports.registerPushDevice = functions.https.onCall(async (data, context) => {
  if (!context.auth) throw new functions.https.HttpsError('unauthenticated', 'Sign in required');
  const authTime = context.auth.token?.auth_time;
  if (!Number.isFinite(authTime) || authTime <= 0 || data?.subjectUid !== context.auth.uid ||
      !/^[a-f0-9]{32}$/.test(data?.installationId || '') ||
      !['register','remove','claim'].includes(data?.operation) ||
      (data.operation === 'register' && (typeof data.token !== 'string' || !data.token || data.token.length > 4096)) ||
      (data.operation !== 'remove' && (typeof data.deviceId !== 'string' || data.deviceId.length > 200))) {
    throw new functions.https.HttpsError('invalid-argument', 'Invalid push registration');
  }
  return register(getFirestore(), context.auth.uid, authTime, data);
});
Object.defineProperty(exports, '_internals', {value:{register, stale, tokenKey}});
