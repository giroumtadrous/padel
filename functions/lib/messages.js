'use strict';

/**
 * Pure helpers that build notification content. Kept free of Firebase
 * imports so they can be unit-tested with `node --test`.
 */

const TIME_ZONE = 'Africa/Cairo';

/** How far ahead (minutes) the reminder job looks for games. The job runs
 *  every 15 minutes, so each game gets its reminder ~60–75 minutes ahead. */
const REMINDER_WINDOW_MINUTES = 75;

/** Screen the app should open when the notification is tapped. */
const ROUTES = {
  booking: '/bookings',
  venueAdmin: '/admin',
  payments: '/payments',
};

/** "18:30" in Cairo time. */
function formatTime(date) {
  return new Intl.DateTimeFormat('en-GB', {
    timeZone: TIME_ZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).format(date);
}

/** "Sat 29 Nov" in Cairo time. */
function formatDay(date) {
  return new Intl.DateTimeFormat('en-GB', {
    timeZone: TIME_ZONE,
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  }).format(date);
}

/** Should this booking get a reminder now? */
function needsReminder(booking, now) {
  if (!booking || booking.reminderSent) return false;
  if (booking.status !== 'upcoming') return false;
  if (booking.paymentStatus === 'rejected') return false;
  const start = booking.startTime;
  if (!(start instanceof Date)) return false;
  const minutesAway = (start.getTime() - now.getTime()) / 60000;
  return minutesAway > 0 && minutesAway <= REMINDER_WINDOW_MINUTES;
}

function reminderMessage(booking, now) {
  const minutesAway = Math.max(1, Math.round((booking.startTime.getTime() - now.getTime()) / 60000));
  const when = minutesAway >= 55
    ? 'in about an hour'
    : `in ${minutesAway} min`;
  const place = [booking.courtName, booking.venueName].filter(Boolean).join(' · ');
  return {
    type: 'booking_reminder',
    title: 'Your game starts soon 🎾',
    message: `${place || 'Your court'} at ${formatTime(booking.startTime)} — ${when}. Don't be late!`,
    route: ROUTES.booking,
  };
}

function whenText(booking) {
  return booking.startTime instanceof Date
    ? `${formatDay(booking.startTime)} at ${formatTime(booking.startTime)}`
    : booking.date || '';
}

/** For venue owners / court admins. They don't review payments — Malaaby does. */
function newBookingMessage(booking) {
  const pending = booking.paymentStatus === 'pending_verification';
  return {
    type: 'new_booking',
    title: 'New booking',
    message: `${booking.courtName || 'A court'} · ${whenText(booking)}` +
      (pending ? '. Malaaby is confirming the player\'s payment.' : '.'),
    route: ROUTES.venueAdmin,
  };
}

/** For Malaaby admins: a payment screenshot to check. */
function paymentReviewMessage(booking) {
  return {
    type: 'payment_review',
    title: 'Payment to review',
    message: `${booking.venueName ? `${booking.venueName} · ` : ''}${booking.courtName || 'A court'} · ` +
      `${whenText(booking)}. Check the screenshot and approve it.`,
    route: ROUTES.payments,
  };
}

function cancelledBookingMessage(booking) {
  const when = booking.startTime instanceof Date
    ? `${formatDay(booking.startTime)} at ${formatTime(booking.startTime)}`
    : booking.date || '';
  return {
    type: 'booking_cancelled',
    title: 'Booking cancelled',
    message: `${booking.courtName || 'A court'} · ${when} was cancelled by the player. The slot is free again.`,
    route: ROUTES.venueAdmin,
  };
}

/** For Malaaby admins: a venue owner asked to be paid. */
function payoutRequestMessage(request) {
  const amount = Math.round(Number(request.amount) || 0).toLocaleString('en');
  return {
    type: 'payout_request',
    title: 'Payout request',
    message: `${request.venueName || 'A venue'} asks for EGP ${amount}. Open Money to pay them.`,
    route: ROUTES.venueAdmin,
  };
}

/** For a player who asked to hear when a taken slot frees up. */
function slotFreeMessage(alert, startTime) {
  const when = startTime instanceof Date
    ? `${formatDay(startTime)} at ${formatTime(startTime)}`
    : alert.date || '';
  const place = [alert.courtName, alert.venueName].filter(Boolean).join(' · ');
  return {
    type: 'slot_free',
    title: 'A slot you wanted is free 🎾',
    message: `${place || 'The court'} · ${when} is available again. Book it before someone else does!`,
    route: `/venues/${alert.venueId}?date=${alert.date}`,
  };
}

/** True when a slot went from taken (booked / held / maintenance) to available. */
function slotBecameFree(before, after) {
  return !!before && !!after && before.status !== 'available' && after.status === 'available';
}

/** Screen for a notification: its own route, else the booking it is about. */
function routeFor(notification) {
  if (typeof notification.route === 'string' && notification.route.startsWith('/')) return notification.route;
  if (notification.bookingId) return `${ROUTES.booking}?booking=${notification.bookingId}`;
  return ROUTES.booking;
}

/** A booking becomes "completed" once its game has started. */
function shouldComplete(booking, now) {
  return booking.status === 'upcoming' &&
    booking.startTime instanceof Date &&
    booking.startTime.getTime() <= now.getTime();
}

/** True when a booking went from active to cancelled by the player
 *  (not by an admin rejecting the payment — the player is told about that). */
function wasCancelledByPlayer(before, after) {
  return before.status !== 'cancelled' &&
    after.status === 'cancelled' &&
    after.paymentStatus !== 'rejected';
}

/** Firestore Timestamps → Dates for the fields the helpers read. */
function toBooking(data) {
  const toDate = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v);
  return { ...data, startTime: toDate(data.startTime), endTime: toDate(data.endTime) };
}

module.exports = {
  TIME_ZONE,
  REMINDER_WINDOW_MINUTES,
  ROUTES,
  formatTime,
  formatDay,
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
};
