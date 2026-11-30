'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const m = require('../lib/messages');
const { tokensFor } = require('../lib/push');

// 2026-11-29 16:00 UTC = 18:00 in Cairo (UTC+2).
const now = new Date('2026-11-29T16:00:00Z');
const inMinutes = (min) => new Date(now.getTime() + min * 60000);

const booking = (over = {}) => ({
  userId: 'u1',
  venueId: 'v1',
  courtId: 'c1',
  venueName: 'Smash Padel Club',
  courtName: 'Court 1',
  status: 'upcoming',
  paymentStatus: 'paid',
  startTime: inMinutes(65),
  ...over,
});

test('needsReminder: game 65 min away gets a reminder', () => {
  assert.equal(m.needsReminder(booking(), now), true);
});

test('needsReminder: skips games too far away, past, cancelled, rejected or already reminded', () => {
  assert.equal(m.needsReminder(booking({ startTime: inMinutes(120) }), now), false);
  assert.equal(m.needsReminder(booking({ startTime: inMinutes(-5) }), now), false);
  assert.equal(m.needsReminder(booking({ status: 'cancelled' }), now), false);
  assert.equal(m.needsReminder(booking({ paymentStatus: 'rejected' }), now), false);
  assert.equal(m.needsReminder(booking({ reminderSent: true }), now), false);
  assert.equal(m.needsReminder(booking({ startTime: 'not a date' }), now), false);
});

test('reminderMessage uses Cairo time and routes to bookings', () => {
  const msg = m.reminderMessage(booking(), now);
  assert.equal(msg.type, 'booking_reminder');
  assert.equal(msg.route, '/bookings');
  assert.match(msg.message, /Court 1 · Smash Padel Club at 19:05/);
  assert.match(msg.message, /in about an hour/);
});

test('reminderMessage: short notice says minutes', () => {
  const msg = m.reminderMessage(booking({ startTime: inMinutes(20) }), now);
  assert.match(msg.message, /in 20 min/);
});

test('owners get a plain "New booking" — they do not review payments', () => {
  const pending = m.newBookingMessage(booking({ paymentStatus: 'pending_verification' }));
  assert.equal(pending.title, 'New booking');
  assert.equal(pending.route, '/admin');
  assert.match(pending.message, /Malaaby is confirming/);
  assert.doesNotMatch(pending.message, /approve/);
  const paid = m.newBookingMessage(booking());
  assert.doesNotMatch(paid.message, /confirming/);
});

test('admins get "Payment to review" that opens the Payments tab', () => {
  const msg = m.paymentReviewMessage(booking({ paymentStatus: 'pending_verification' }));
  assert.equal(msg.title, 'Payment to review');
  assert.equal(msg.route, '/payments');
  assert.match(msg.message, /Smash Padel Club · Court 1/);
});

test('wasCancelledByPlayer ignores admin payment rejections', () => {
  assert.equal(m.wasCancelledByPlayer({ status: 'upcoming' }, { status: 'cancelled', paymentStatus: 'paid' }), true);
  assert.equal(m.wasCancelledByPlayer({ status: 'upcoming' }, { status: 'cancelled', paymentStatus: 'rejected' }), false);
  assert.equal(m.wasCancelledByPlayer({ status: 'cancelled' }, { status: 'cancelled' }), false);
});

test('toBooking converts Firestore Timestamps', () => {
  const ts = { toDate: () => now };
  assert.equal(m.toBooking({ startTime: ts }).startTime, now);
});

test('tokensFor merges the token list with the legacy single token', () => {
  assert.deepEqual(tokensFor({ fcmTokens: ['a', 'b'], fcmToken: 'b' }).sort(), ['a', 'b']);
  assert.deepEqual(tokensFor({ fcmToken: 'x' }), ['x']);
  assert.deepEqual(tokensFor({}), []);
  assert.deepEqual(tokensFor(undefined), []);
});

test('routeFor prefers the notification route, else opens its booking', () => {
  assert.equal(m.routeFor({ route: '/payments', bookingId: 'b1' }), '/payments');
  assert.equal(m.routeFor({ bookingId: 'b1' }), '/bookings?booking=b1');
  assert.equal(m.routeFor({ route: 'not-a-path' }), '/bookings');
});

test('shouldComplete: only upcoming games whose start time has passed', () => {
  assert.equal(m.shouldComplete(booking({ startTime: inMinutes(-1) }), now), true);
  assert.equal(m.shouldComplete(booking({ startTime: inMinutes(0) }), now), true);
  assert.equal(m.shouldComplete(booking({ startTime: inMinutes(5) }), now), false);
  assert.equal(m.shouldComplete(booking({ startTime: inMinutes(-60), status: 'cancelled' }), now), false);
  assert.equal(m.shouldComplete(booking({ startTime: inMinutes(-60), status: 'completed' }), now), false);
});

test('admins hear about payout requests', () => {
  const msg = m.payoutRequestMessage({ venueName: 'Smash Padel Club', amount: 1250 });
  assert.equal(msg.type, 'payout_request');
  assert.equal(msg.route, '/admin');
  assert.match(msg.message, /Smash Padel Club asks for EGP 1,250/);
});

test('slotBecameFree: only taken → available', () => {
  assert.equal(m.slotBecameFree({ status: 'booked' }, { status: 'available' }), true);
  assert.equal(m.slotBecameFree({ status: 'held' }, { status: 'available' }), true);
  assert.equal(m.slotBecameFree({ status: 'available' }, { status: 'available' }), false);
  assert.equal(m.slotBecameFree({ status: 'available' }, { status: 'booked' }), false);
  assert.equal(m.slotBecameFree(undefined, { status: 'available' }), false);
});

test('slotFreeMessage opens the venue on that day', () => {
  const msg = m.slotFreeMessage(
    { venueId: 'v1', date: '2026-11-29', courtName: 'Court 1', venueName: 'Smash Padel Club' },
    inMinutes(120),
  );
  assert.equal(msg.type, 'slot_free');
  assert.equal(msg.route, '/venues/v1?date=2026-11-29');
  assert.match(msg.message, /Court 1 · Smash Padel Club · Sun 29 Nov at 20:00 is available again/);
});
