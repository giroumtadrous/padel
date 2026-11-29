// Security-rule tests. Run from this folder:  npm install && npm test
// (starts the Firestore emulator, runs the tests, stops it).
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, writeBatch, collection, serverTimestamp, Timestamp } from 'firebase/firestore';

let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'padel-rules-test',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'), host: '127.0.0.1', port: 8080 },
  });
});
after(() => env.cleanup());

const pending = {
  userId: 'player', venueId: 'v1', courtId: 'c1', courtName: 'Court 1', date: '2026-12-01',
  status: 'upcoming', paymentStatus: 'pending_verification', totalPrice: 400, slotIds: ['s1'],
};

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/owner'), { managedVenueIds: ['v1'] });
    await setDoc(doc(db, 'users/otherOwner'), { managedVenueIds: ['v2'] });
    await setDoc(doc(db, 'users/courtAdmin'), { managedCourtIds: ['v1::c1'] });
    await setDoc(doc(db, 'users/stranger'), {});
    await setDoc(doc(db, 'users/player'), {});
    await setDoc(doc(db, 'users/boss'), { role: 'admin' });
    await setDoc(doc(db, 'bookings/b1'), pending);
    await setDoc(doc(db, 'bookings/b2'), { ...pending, venueId: 'v2' });
    await setDoc(doc(db, 'bookings/paid'), { ...pending, paymentStatus: 'paid' });
    await setDoc(doc(db, 'venues/v1/courts/c1/slots/2026-12-01/times/s1'), { status: 'booked', bookingId: 'b1' });
  });
});

const dbAs = (uid) => env.authenticatedContext(uid).firestore();
const note = (over = {}) => ({ userId: 'player', title: 'Payment approved', message: 'ok', read: false, bookingId: 'b1', createdAt: serverTimestamp(), ...over });

// Mirrors BookingService.verifyPayment (approve).
function approve(db, bookingId = 'b1', n = {}) {
  const batch = writeBatch(db);
  batch.update(doc(db, 'bookings', bookingId), { paymentStatus: 'paid' });
  batch.set(doc(collection(db, 'notifications')), note({ bookingId, ...n }));
  return batch.commit();
}
// Mirrors BookingService.verifyPayment (reject).
function reject(db) {
  const batch = writeBatch(db);
  batch.update(doc(db, 'bookings/b1'), { paymentStatus: 'rejected', status: 'cancelled', cancelledAt: Timestamp.now() });
  batch.set(doc(collection(db, 'notifications')), note({ title: 'Payment rejected' }));
  batch.update(doc(db, 'venues/v1/courts/c1/slots/2026-12-01/times/s1'), { status: 'available', bookingId: null });
  return batch.commit();
}

test('venue owner can approve a pending deposit (+ notify the player)', () => assertSucceeds(approve(dbAs('owner'))));
test('venue owner can reject a pending deposit (+ notify, free the slot)', () => assertSucceeds(reject(dbAs('owner'))));
test('court admin can approve for their court', () => assertSucceeds(approve(dbAs('courtAdmin'))));
test('full admin can still approve', () => assertSucceeds(approve(dbAs('boss'))));
test('player can still cancel their own booking', () =>
  assertSucceeds(updateDoc(doc(dbAs('player'), 'bookings/b1'), { status: 'cancelled' })));

test('stranger cannot approve', () => assertFails(approve(dbAs('stranger'))));
test('owner of another venue cannot approve', () => assertFails(approve(dbAs('otherOwner'))));
test('owner cannot approve a booking at another venue', () => assertFails(approve(dbAs('owner'), 'b2')));
test('owner cannot re-review an already paid booking', () => assertFails(approve(dbAs('owner'), 'paid')));
test('owner cannot change the price while approving', () =>
  assertFails(updateDoc(doc(dbAs('owner'), 'bookings/b1'), { paymentStatus: 'paid', totalPrice: 1 })));
test('owner cannot reject without cancelling', () =>
  assertFails(updateDoc(doc(dbAs('owner'), 'bookings/b1'), { paymentStatus: 'rejected' })));
test('owner cannot notify someone other than the booking player', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'notifications/x'), note({ userId: 'stranger' }))));
test('owner cannot send a notification about another venue\'s booking', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'notifications/x'), note({ bookingId: 'b2' }))));
test('owner cannot send a notification for a booking that does not exist', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'notifications/x'), note({ bookingId: 'nope' }))));
test('player cannot create notifications', () =>
  assertFails(setDoc(doc(dbAs('player'), 'notifications/x'), note())));
