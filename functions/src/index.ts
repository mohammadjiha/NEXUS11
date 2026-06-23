/**
 * functions/src/index.ts - Nexus Firebase Cloud Functions
 *
 * Deploy: cd functions && npm run build && firebase deploy --only functions
 *
 * Exports:
 *   onNotificationCreated    - Firestore trigger, sends FCM push
 *   resetPasswordViaPhone    - Callable, resets password after OTP verification
 *   sendSubscriptionReminders - Scheduled daily at 08:00 Asia/Amman
 *                               Sends expiry warnings at 3d / 2d / 1d / 0d
 *                               and a payment-due reminder when balance > 0
 */

import * as functions from 'firebase-functions';
import * as admin from 'firebase-admin';

admin.initializeApp();

const db        = admin.firestore();
const messaging = admin.messaging();

// ---------------------------------------------------------------------------
// onNotificationCreated
// ---------------------------------------------------------------------------

export const onNotificationCreated = functions
  .region('us-central1')
  .firestore.document('users/{uid}/notifications/{notificationId}')
  .onCreate(async (snap, context) => {
    const data = snap.data();
    const uid  = context.params.uid as string;

    let fcmToken: string | undefined;
    try {
      const userSnap = await db.collection('users').doc(uid).get();
      fcmToken = userSnap.data()?.fcmToken as string | undefined;
    } catch (err) {
      functions.logger.error('Failed to fetch user ' + uid, err);
      return;
    }

    if (!fcmToken) {
      functions.logger.info('No FCM token for user ' + uid);
      return;
    }

    const title: string = data.title ?? 'Nexus';
    const body: string  = data.body  ?? '';
    const type: string  = data.type  ?? 'general';
    const route: string = data.route ?? '/dashboard';

    try {
      await messaging.send({
        token: fcmToken,
        notification: { title, body },
        data: { route, type },
        android: {
          priority: 'high',
          notification: { channelId: 'nexus_push_channel', priority: 'high', defaultSound: true },
        },
        apns: {
          payload: { aps: { sound: 'default', badge: 1, contentAvailable: true } },
          headers: { 'apns-priority': '10' },
        },
      });
      functions.logger.info('FCM sent to ' + uid + ' type=' + type);
    } catch (err) {
      functions.logger.error('FCM failed for ' + uid, err);
      if (isInvalidTokenError(err)) {
        await db.collection('users').doc(uid)
          .update({ fcmToken: admin.firestore.FieldValue.delete() });
      }
    }
  });

// ---------------------------------------------------------------------------
// resetPasswordViaPhone
//
// Security:
//   - context.auth enforced (unauthenticated callers rejected)
//   - context.auth.token.phone_number set by Firebase after OTP (not forgeable)
//   - accountRecovery queried server-side via Admin SDK
//   - admin.auth().updateUser() updates the email/password account UID
// ---------------------------------------------------------------------------

export const resetPasswordViaPhone = functions
  .region('us-central1')
  .https.onCall(async (data, context) => {

    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Phone OTP required.');
    }

    const verifiedPhone = context.auth.token.phone_number as string | undefined;
    if (!verifiedPhone) {
      throw new functions.https.HttpsError('failed-precondition', 'No verified phone number.');
    }

    const payload     = data as Record<string, unknown>;
    const newPassword = ((payload.newPassword as string) ?? '').trim();
    if (newPassword.length < 6) {
      throw new functions.https.HttpsError('invalid-argument', 'Password must be at least 6 characters.');
    }

    const phoneKey     = verifiedPhone.replace(/\D/g, '');
    const recoverySnap = await db.collection('accountRecovery').doc(phoneKey).get();

    if (!recoverySnap.exists) {
      throw new functions.https.HttpsError('not-found', 'No account linked to this phone number.');
    }

    const recoveryData = recoverySnap.data() as Record<string, unknown>;
    const uid          = recoveryData.uid as string | undefined;
    if (!uid) {
      throw new functions.https.HttpsError('internal', 'Incomplete account data.');
    }

    await admin.auth().updateUser(uid, { password: newPassword });
    functions.logger.info('Password reset: uid=' + uid + ' phone=' + verifiedPhone);

    const email = (recoveryData.email as string | undefined) ?? '';
    return { success: true, email };
  });

// ---------------------------------------------------------------------------
// sendSubscriptionReminders — runs every day at 08:00 Jordan time
// ---------------------------------------------------------------------------
//
// For each player whose subscriptionEnd falls exactly 3, 2, 1, or 0 days
// from today, we write a notification doc to users/{uid}/notifications/.
// The doc ID is deterministic (e.g. "expiry_3d_2025-12-01") so:
//   • First run  → doc doesn't exist → onCreate fires → FCM push sent
//   • Later runs → doc already exists → onUpdate fires → no duplicate push
//
// A separate payment-reminder doc is written when amountRemaining > 0.
// ---------------------------------------------------------------------------

export const sendSubscriptionReminders = functions
  .region('us-central1')
  .pubsub.schedule('0 8 * * *')
  .timeZone('Asia/Amman')
  .onRun(async (_context) => {
    const now   = new Date();
    const today = new Date(
      Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())
    );

    // Fetch all player docs (filter in-memory to avoid compound index issues)
    const snap = await db.collection('users')
      .where('role', '==', 'player')
      .get();

    const REMINDER_DAYS = [3, 2, 1, 0];
    const MS_PER_DAY    = 24 * 60 * 60 * 1000;

    // Firestore batch — max 500 ops; we flush every 400 to stay safe
    const BATCH_LIMIT = 400;
    let batch   = db.batch();
    let opCount = 0;

    const flush = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch   = db.batch();
        opCount = 0;
      }
    };

    const enqueue = async (
      ref: admin.firestore.DocumentReference,
      data: Record<string, unknown>
    ) => {
      batch.set(ref, data);           // create → onCreate → FCM; update → no FCM
      opCount++;
      if (opCount >= BATCH_LIMIT) await flush();
    };

    for (const doc of snap.docs) {
      const data = doc.data() as Record<string, unknown>;

      // Skip deleted players
      if (data['isDeleted'] === true) continue;

      const subEndTs = data['subscriptionEnd'];
      if (!subEndTs || typeof (subEndTs as admin.firestore.Timestamp).toDate !== 'function') continue;

      const subEnd    = (subEndTs as admin.firestore.Timestamp).toDate();
      const subEndDay = new Date(
        Date.UTC(subEnd.getUTCFullYear(), subEnd.getUTCMonth(), subEnd.getUTCDate())
      );
      const daysLeft  = Math.round((subEndDay.getTime() - today.getTime()) / MS_PER_DAY);

      if (!REMINDER_DAYS.includes(daysLeft)) continue;

      const uid        = doc.id;
      const endDateStr = subEnd.toISOString().split('T')[0];   // "2025-12-01"
      const notifCol   = db.collection('users').doc(uid).collection('notifications');

      // ── Expiry reminder ────────────────────────────────────────────────────
      const firstName   = (data['firstName'] as string | undefined) ?? '';
      const lastName    = (data['lastName']  as string | undefined) ?? '';
      const name        = [firstName, lastName].filter(Boolean).join(' ') || 'عزيزي اللاعب';

      const { title: exTitle, body: exBody } = buildExpiryMessage(daysLeft, name);

      await enqueue(notifCol.doc(`expiry_${daysLeft}d_${endDateStr}`), {
        title:     exTitle,
        body:      exBody,
        type:      'subscription_reminder',
        route:     '/dashboard',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      // ── Payment reminder (only when balance is outstanding) ────────────────
      const amountRemaining = Number(data['amountRemaining'] ?? 0);
      if (amountRemaining > 0) {
        await enqueue(notifCol.doc(`payment_reminder_${daysLeft}d_${endDateStr}`), {
          title:     '💰 تذكير بالمدفوعات',
          body:      `${name}، لديك مبلغ ${amountRemaining} JD غير مدفوع. يرجى التواصل مع المدرب لإتمام الدفع.`,
          type:      'payment_reminder',
          route:     '/dashboard',
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    }

    await flush();
    functions.logger.info(
      `sendSubscriptionReminders: processed ${snap.size} players, today=${today.toISOString()}`
    );
  });

// ── Expiry message builder ─────────────────────────────────────────────────────

function buildExpiryMessage(
  daysLeft: number,
  name: string
): { title: string; body: string } {
  switch (daysLeft) {
    case 3:
      return {
        title: '⚠️ اشتراكك ينتهي بعد 3 أيام',
        body:  `${name}، اشتراكك ينتهي بعد 3 أيام. تواصل مع المدرب لتجديده قبل فوات الأوان.`,
      };
    case 2:
      return {
        title: '⚠️ اشتراكك ينتهي بعد يومين',
        body:  `${name}، تبقّى يومان فقط على انتهاء اشتراكك. جدّد الآن!`,
      };
    case 1:
      return {
        title: '🔔 اشتراكك ينتهي غداً!',
        body:  `${name}، اشتراكك ينتهي غداً. تواصل مع المدرب فوراً لتجديده.`,
      };
    case 0:
      return {
        title: '❌ انتهى اشتراكك اليوم',
        body:  `${name}، انتهى اشتراكك اليوم. تواصل مع المدرب لتجديده والاستمرار في تدريبك.`,
      };
    default:
      return { title: 'تذكير الاشتراك', body: '' };
  }
}

// ---------------------------------------------------------------------------
// broadcastToAllUsers — Callable, super-admin only
// ---------------------------------------------------------------------------
//
// Fan-out a notification to every non-deleted user in the app.
// Also writes a record to `sa_broadcasts` for history.
//
// Input: { title: string, body: string, type?: string, route?: string }
// ---------------------------------------------------------------------------

export const broadcastToAllUsers = functions
  .region('us-central1')
  .https.onCall(async (data, context) => {

    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Must be signed in.');
    }

    // Verify super-admin role server-side
    const callerSnap = await db.collection('users').doc(context.auth.uid).get();
    const callerRole = (callerSnap.data()?.role as string | undefined) ?? '';
    if (callerRole !== 'super_admin' && callerRole !== 'superAdmin' && callerRole !== 'dev') {
      throw new functions.https.HttpsError('permission-denied', 'Super admin only.');
    }

    const payload   = data as Record<string, unknown>;
    const title     = ((payload.title  as string) ?? '').trim();
    const body      = ((payload.body   as string) ?? '').trim();
    const type      = ((payload.type   as string) ?? 'broadcast').trim();
    const route     = ((payload.route  as string) ?? '/dashboard').trim();

    if (!title || !body) {
      throw new functions.https.HttpsError('invalid-argument', 'title and body required.');
    }

    // Query all non-deleted users
    const usersSnap = await db.collection('users')
      .where('isDeleted', '!=', true)
      .get();

    const BATCH_LIMIT = 400;
    let batch   = db.batch();
    let opCount = 0;
    let sentTo  = 0;

    const flushBroadcast = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch   = db.batch();
        opCount = 0;
      }
    };

    for (const doc of usersSnap.docs) {
      const uid      = doc.id;
      const notifRef = db.collection('users').doc(uid)
        .collection('notifications').doc();

      batch.set(notifRef, {
        title,
        body,
        type,
        route,
        read:      false,
        senderId:  context.auth.uid,
        sentBy:    context.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      opCount++;
      sentTo++;

      if (opCount >= BATCH_LIMIT) await flushBroadcast();
    }

    await flushBroadcast();

    // Store broadcast record for history
    await db.collection('sa_broadcasts').add({
      title,
      body,
      type,
      route,
      sentBy:    context.auth.uid,
      sentCount: sentTo,
      sentAt:    admin.firestore.FieldValue.serverTimestamp(),
    });

    functions.logger.info(
      `broadcastToAllUsers: sent by ${context.auth.uid}, recipients=${sentTo}`
    );

    return { success: true, sentCount: sentTo };
  });

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

function isInvalidTokenError(err: unknown): boolean {
  if (err && typeof err === 'object' && 'errorInfo' in err) {
    const info = (err as { errorInfo?: { code?: string } }).errorInfo;
    const code = info?.code ?? '';
    return code === 'messaging/invalid-registration-token'
        || code === 'messaging/registration-token-not-registered';
  }
  return false;
}
