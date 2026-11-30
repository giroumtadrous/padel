'use strict';

/**
 * Push notifications for Malaaby.
 *
 * Everything the app shows in the bell is a document in `notifications`.
 * `sendPushForNotification` turns each new document into a real push to
 * every device the user is signed in on, so the in-app list and the push
 * always match. The other functions only *create* notification documents:
 *
 *   • bookingReminders          — every 15 min, reminds players ~1 h before
 *                                 their game.
 *   • notifyVenueOnNewBooking   — tells venue owners / court admins about a
 *                                 new booking (and when a deposit needs review).
 *   • notifyVenueOnCancellation — tells them when a player cancels.
 *   • notifySlotWatchers        — tells players who tapped "Notify" on a taken
 *                                 slot that it is free again.
 *
 * Payment approved / rejected notifications are already written by the app
 * (BookingService.verifyPayment) and are pushed by the same trigger.
 */

const { setGlobalOptions } = require('firebase-functions/v2');
const { onDocumentCreated, onDocumentUpdated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const logger = require('firebase-functions/logger');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');

const { sendToUser } = require('./lib/push');
const {
  TIME_ZONE,
  REMINDER_WINDOW_MINUTES,
  needsReminder,
  reminderMessage,
  newBookingMessage,
  paymentReviewMessage,
  payoutRequestMessage,
  slotFreeMessage,
  slotBecameFree,
  cancelledBookingMessage,
  wasCancelledByPlayer,
  toBooking,
  routeFor,
  shouldComplete,
} = require('./lib/messages');

initializeApp();
const db = getFirestore();

// Must be compatible with your Firestore database location
// (Firebase Console → Firestore → the location shown at the top).
// nam5 / us-* → 'us-central1'; eur3 / europe-* → 'europe-west1'.
setGlobalOptions({ region: 'us-central1', maxInstances: 10 });

// ── Every notification document → push ────────────────────────────────────

exports.sendPushForNotification = onDocumentCreated('notifications/{notificationId}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const n = snap.data();
  if (!n.userId || n.pushSentAt) return;

  const result = await sendToUser(db, n.userId, {
    title: n.title || 'Malaaby',
    body: n.message || '',
    data: {
      notificationId: snap.id,
      bookingId: n.bookingId,
      type: n.type || 'general',
      route: routeFor(n),
    },
  });

  await snap.ref.update({
    pushSentAt: FieldValue.serverTimestamp(),
    pushDelivered: result.successCount,
  });
});

// ── Game reminders ─────────────────────────────────────────────────────────

exports.bookingReminders = onSchedule(
  { schedule: 'every 15 minutes', timeZone: TIME_ZONE },
  async () => {
    const now = new Date();
    const until = new Date(now.getTime() + REMINDER_WINDOW_MINUTES * 60000);

    // Single-field range query — no composite index needed.
    const snap = await db.collection('bookings')
      .where('startTime', '>', Timestamp.fromDate(now))
      .where('startTime', '<=', Timestamp.fromDate(until))
      .get();

    let sent = 0;
    for (const doc of snap.docs) {
      if (!needsReminder(toBooking(doc.data()), now)) continue;

      // Transaction so overlapping runs can never remind twice.
      const created = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        const booking = toBooking(fresh.data());
        if (!needsReminder(booking, now)) return false;

        const msg = reminderMessage(booking, now);
        tx.set(db.collection('notifications').doc(), {
          userId: booking.userId,
          title: msg.title,
          message: msg.message,
          type: msg.type,
          route: `${msg.route}?booking=${doc.id}`,
          bookingId: doc.id,
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
        tx.update(doc.ref, { reminderSent: true });
        return true;
      });
      if (created) sent++;
    }
    logger.info('Reminder run finished', { checked: snap.size, sent });
  },
);

// ── Mark started games as completed ────────────────────────────────────────

exports.completeStartedBookings = onSchedule(
  { schedule: 'every 15 minutes', timeZone: TIME_ZONE },
  async () => {
    const now = new Date();
    let completed = 0;
    // Page through in batches (Firestore batches hold up to 500 writes).
    for (;;) {
      const snap = await db.collection('bookings')
        .where('status', '==', 'upcoming')
        .where('startTime', '<=', Timestamp.fromDate(now))
        .limit(300)
        .get();
      const due = snap.docs.filter((d) => shouldComplete(toBooking(d.data()), now));
      if (due.length === 0) break;
      const batch = db.batch();
      for (const d of due) {
        batch.update(d.ref, { status: 'completed', completedAt: FieldValue.serverTimestamp() });
      }
      await batch.commit();
      completed += due.length;
      if (snap.size < 300) break;
    }
    logger.info('Completed started bookings', { completed });
  },
);

// ── Venue owner / court admin alerts ───────────────────────────────────────

/** Everyone who manages the booking's venue or court, minus the player. */
async function venueManagersFor(booking) {
  const ids = new Set();

  const venueSnap = await db.collection('venues').doc(booking.venueId).get();
  if (venueSnap.exists) {
    const v = venueSnap.data();
    (v.venueOwnerIds || []).forEach((id) => ids.add(id));
    if (v.venueOwnerId) ids.add(v.venueOwnerId);
  }

  const courtAdmins = await db.collection('users')
    .where('managedCourtIds', 'array-contains', `${booking.venueId}::${booking.courtId}`)
    .get();
  courtAdmins.forEach((d) => ids.add(d.id));

  ids.delete(booking.userId);
  return [...ids].filter(Boolean);
}

async function writeNotifications(userIds, bookingId, msg) {
  if (userIds.length === 0) return 0;
  const batch = db.batch();
  for (const userId of userIds) {
    batch.set(db.collection('notifications').doc(), {
      userId,
      title: msg.title,
      message: msg.message,
      type: msg.type,
      route: msg.route,
      bookingId,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
  return userIds.length;
}

async function notifyManagers(booking, bookingId, msg) {
  return writeNotifications(await venueManagersFor(booking), bookingId, msg);
}

/** Malaaby admins (role == 'admin') — they review payments. */
async function appAdmins(exceptUserId) {
  const snap = await db.collection('users').where('role', '==', 'admin').get();
  return snap.docs.map((d) => d.id).filter((id) => id !== exceptUserId);
}

exports.notifyVenueOnNewBooking = onDocumentCreated('bookings/{bookingId}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const booking = toBooking(snap.data());
  if (!booking.venueId || booking.status === 'cancelled') return;

  const owners = await notifyManagers(booking, snap.id, newBookingMessage(booking));
  let admins = 0;
  if (booking.paymentStatus === 'pending_verification') {
    admins = await writeNotifications(await appAdmins(booking.userId), snap.id, paymentReviewMessage(booking));
  }
  logger.info('New booking alert', { bookingId: snap.id, owners, admins });
});

exports.notifyAdminsOnPayoutRequest = onDocumentCreated('payoutRequests/{requestId}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const request = snap.data();
  const admins = await appAdmins(request.requestedBy);
  const sent = await writeNotifications(admins, null, payoutRequestMessage(request));
  logger.info('Payout request alert', { requestId: snap.id, admins: sent });
});

exports.notifyVenueOnCancellation = onDocumentUpdated('bookings/{bookingId}', async (event) => {
  const before = event.data?.before?.data();
  const after = event.data?.after?.data();
  if (!before || !after || !wasCancelledByPlayer(before, after)) return;
  const booking = toBooking(after);
  if (!booking.venueId) return;
  const count = await notifyManagers(booking, event.params.bookingId, cancelledBookingMessage(booking));
  logger.info('Cancellation alert', { bookingId: event.params.bookingId, managers: count });
});

// ── "Notify me when it's free" ─────────────────────────────────────────────

exports.notifySlotWatchers = onDocumentUpdated(
  'venues/{venueId}/courts/{courtId}/slots/{date}/times/{slotId}',
  async (event) => {
    const before = event.data?.before?.data();
    const after = event.data?.after?.data();
    if (!slotBecameFree(before, after)) return;

    const { venueId, date, slotId } = event.params;
    const alerts = await db.collection('slotAlerts')
      .where('venueId', '==', venueId)
      .where('slotId', '==', slotId)
      .get();
    if (alerts.empty) return;

    const startTime = toBooking(after).startTime;
    const stillAhead = startTime instanceof Date && startTime.getTime() > Date.now();
    const batch = db.batch();
    for (const doc of alerts.docs) {
      const alert = { ...doc.data(), venueId, date };
      if (stillAhead) {
        const msg = slotFreeMessage(alert, startTime);
        batch.set(db.collection('notifications').doc(), {
          userId: alert.userId,
          title: msg.title,
          message: msg.message,
          type: msg.type,
          route: msg.route,
          bookingId: null,
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      batch.delete(doc.ref);
    }
    await batch.commit();
    logger.info('Slot free alert', { venueId, slotId, players: alerts.size, notified: stillAhead });
  },
);
