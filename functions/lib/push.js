'use strict';

const logger = require('firebase-functions/logger');
const { FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

/** Android channel created by the app (NotificationService._channel). */
const ANDROID_CHANNEL_ID = 'padel_bookings';

/** FCM error codes that mean "this device token is gone for good". */
const DEAD_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

/** All device tokens stored on a user document (new list + legacy field). */
function tokensFor(userData) {
  const tokens = new Set(Array.isArray(userData?.fcmTokens) ? userData.fcmTokens : []);
  if (typeof userData?.fcmToken === 'string' && userData.fcmToken) tokens.add(userData.fcmToken);
  return [...tokens].filter((t) => typeof t === 'string' && t.length > 0);
}

/**
 * Sends a push to every device of [userId] and removes tokens FCM reports
 * as dead. Returns { successCount, failureCount, tokenCount }.
 */
async function sendToUser(db, userId, { title, body, data = {} }) {
  const userRef = db.collection('users').doc(userId);
  const userSnap = await userRef.get();
  if (!userSnap.exists) {
    logger.warn('Push skipped: user not found', { userId });
    return { successCount: 0, failureCount: 0, tokenCount: 0 };
  }

  const userData = userSnap.data();
  const tokens = tokensFor(userData);
  if (tokens.length === 0) {
    logger.info('Push skipped: user has no device tokens', { userId });
    return { successCount: 0, failureCount: 0, tokenCount: 0 };
  }

  // FCM data values must all be strings.
  const stringData = Object.fromEntries(
    Object.entries(data)
      .filter(([, v]) => v !== undefined && v !== null)
      .map(([k, v]) => [k, String(v)]),
  );

  const response = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: stringData,
    android: {
      priority: 'high',
      notification: {
        channelId: ANDROID_CHANNEL_ID,
        sound: 'default',
        color: '#E63946',
      },
    },
    apns: {
      payload: { aps: { sound: 'default' } },
    },
  });

  const dead = [];
  response.responses.forEach((r, i) => {
    if (!r.success) {
      const code = r.error?.code;
      if (DEAD_TOKEN_CODES.has(code)) dead.push(tokens[i]);
      else logger.warn('Push failed for one device', { userId, code, message: r.error?.message });
    }
  });

  if (dead.length > 0) {
    const update = { fcmTokens: FieldValue.arrayRemove(...dead) };
    if (dead.includes(userData.fcmToken)) update.fcmToken = FieldValue.delete();
    await userRef.update(update);
    logger.info('Removed dead device tokens', { userId, removed: dead.length });
  }

  logger.info('Push sent', {
    userId,
    devices: tokens.length,
    delivered: response.successCount,
    failed: response.failureCount,
  });
  return {
    successCount: response.successCount,
    failureCount: response.failureCount,
    tokenCount: tokens.length,
  };
}

module.exports = { ANDROID_CHANNEL_ID, tokensFor, sendToUser };
