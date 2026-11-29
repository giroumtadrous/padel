// Security-rule tests. Run from this folder:  npm install && npm test
// (starts the Firestore emulator, runs the tests, stops it).
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, getDocs, query, where, writeBatch, collection, serverTimestamp, Timestamp } from 'firebase/firestore';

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

// Payment review is done by Malaaby admins only — not venue owners.
test('admin can approve a pending deposit (+ notify the player)', () => assertSucceeds(approve(dbAs('boss'))));
test('admin can reject a pending deposit (+ notify, free the slot)', () => assertSucceeds(reject(dbAs('boss'))));
test('venue owner cannot approve payments', () => assertFails(approve(dbAs('owner'))));
test('venue owner cannot reject payments', () => assertFails(reject(dbAs('owner'))));
test('court admin cannot approve payments', () => assertFails(approve(dbAs('courtAdmin'))));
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

// ── Payouts ────────────────────────────────────────────────────────────────
const payout = (over = {}) => ({ venueId: 'v1', venueName: 'Smash', amount: 500, method: 'InstaPay', note: '', createdBy: 'boss', createdAt: serverTimestamp(), ...over });
async function seedPayout() {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'payouts/p1'), payout()));
}

test('admin can record a payout', () => assertSucceeds(setDoc(doc(dbAs('boss'), 'payouts/x'), payout())));
test('admin cannot record a zero or negative payout', () =>
  assertFails(setDoc(doc(dbAs('boss'), 'payouts/x'), payout({ amount: 0 }))));
test('admin must sign the payout as themselves', () =>
  assertFails(setDoc(doc(dbAs('boss'), 'payouts/x'), payout({ createdBy: 'someoneElse' }))));
test('venue owner cannot record payouts to themselves', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'payouts/x'), payout({ createdBy: 'owner' }))));
test('venue owner can read their own venue payouts', async () => {
  await seedPayout();
  await assertSucceeds(getDocs(query(collection(dbAs('owner'), 'payouts'), where('venueId', '==', 'v1'))));
});
test('venue owner cannot read another venue\'s payouts', async () => {
  await seedPayout();
  await assertFails(getDocs(query(collection(dbAs('otherOwner'), 'payouts'), where('venueId', '==', 'v1'))));
});
test('players cannot read payouts', async () => {
  await seedPayout();
  await assertFails(getDoc(doc(dbAs('player'), 'payouts/p1')));
});
test('payouts cannot be edited, even by admins', async () => {
  await seedPayout();
  await assertFails(updateDoc(doc(dbAs('boss'), 'payouts/p1'), { amount: 5000 }));
});
test('admin can notify a venue owner about a payout', () =>
  assertSucceeds(setDoc(doc(dbAs('boss'), 'notifications/n1'), note({ userId: 'owner', type: 'payout', bookingId: null }))));
test('venue owner can read their venue bookings (earnings dashboard)', () =>
  assertSucceeds(getDocs(query(collection(dbAs('owner'), 'bookings'), where('venueId', '==', 'v1')))));
test('venue owner cannot read another venue\'s bookings', () =>
  assertFails(getDocs(query(collection(dbAs('owner'), 'bookings'), where('venueId', '==', 'v2')))));
test('admin can read all bookings (finance dashboard)', () =>
  assertSucceeds(getDocs(collection(dbAs('boss'), 'bookings'))));

// ── Payments tab queries (BookingService.pendingPaymentsFor) ───────────────
const pendingQ = (db, ...extra) =>
  getDocs(query(collection(db, 'bookings'), where('paymentStatus', '==', 'pending_verification'), ...extra));

test('admin can list every pending deposit', () => assertSucceeds(pendingQ(dbAs('boss'))));
test('venue owner can still see (read-only) pending bookings at their venue', () =>
  assertSucceeds(pendingQ(dbAs('owner'), where('venueId', '==', 'v1'))));
test('court admin can still see (read-only) pending bookings on their court', () =>
  assertSucceeds(pendingQ(dbAs('courtAdmin'), where('venueId', '==', 'v1'), where('courtId', '==', 'c1'))));
test('venue owner cannot list every pending deposit', () => assertFails(pendingQ(dbAs('owner'))));
test('player cannot list pending deposits', () => assertFails(pendingQ(dbAs('player'), where('venueId', '==', 'v1'))));

// ── Venue owner's day schedule (AdminService.getCourtDailyStatsStream) ──────
test('owner schedule query by court only is refused (the old bug)', () =>
  assertFails(getDocs(query(collection(dbAs('owner'), 'bookings'),
    where('courtId', '==', 'c1'), where('date', '==', '2026-12-01'), where('status', 'in', ['upcoming', 'completed'])))));
test('owner schedule query scoped to their venue is allowed', () =>
  assertSucceeds(getDocs(query(collection(dbAs('owner'), 'bookings'),
    where('venueId', '==', 'v1'), where('date', '==', '2026-12-01'), where('status', 'in', ['upcoming', 'completed'])))));

// ── Venue check-in (BookingService.checkIn) ────────────────────────────────
const checkIn = (uid, id = 'b1', extra = {}) =>
  updateDoc(doc(dbAs(uid), 'bookings', id), { checkedInAt: serverTimestamp(), checkedInBy: uid, ...extra });

test('venue owner can check a player in', () => assertSucceeds(checkIn('owner')));
test('court admin can check a player in on their court', () => assertSucceeds(checkIn('courtAdmin')));
test('owner of another venue cannot check in', () => assertFails(checkIn('otherOwner')));
test('stranger cannot check in', () => assertFails(checkIn('stranger')));
test('owner cannot change anything else while checking in', () => assertFails(checkIn('owner', 'b1', { paymentStatus: 'paid' })));
test('owner cannot check in on behalf of someone else', () =>
  assertFails(updateDoc(doc(dbAs('owner'), 'bookings/b1'), { checkedInAt: serverTimestamp(), checkedInBy: 'boss' })));
test('cancelled bookings cannot be checked in', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'bookings/gone'), { ...pending, status: 'cancelled' }));
  await assertFails(checkIn('owner', 'gone'));
});
