// Security-rule tests. Run from this folder:  npm install && npm test
// (starts the Firestore emulator, runs the tests, stops it).
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc, getDoc, getDocs, query, where, writeBatch, deleteDoc, collection, serverTimestamp, Timestamp } from 'firebase/firestore';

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

// Venue owners cannot change bookings at all (no check-in).
test('venue owner cannot modify a booking', () =>
  assertFails(updateDoc(doc(dbAs('owner'), 'bookings/b1'), { checkedInAt: serverTimestamp(), checkedInBy: 'owner' })));

// ── Venue payment details (venuePayoutInfo) ────────────────────────────────
const info = { method: 'InstaPay', phone: '01012345678', phone2: '', accountName: 'Smash', note: '' };
test('admin can save a venue\'s payment details', () =>
  assertSucceeds(setDoc(doc(dbAs('boss'), 'venuePayoutInfo/v1'), info)));
test('venue owner cannot change payment details', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'venuePayoutInfo/v1'), { ...info, phone: '01099999999' })));
test('venue owner can read their own payment details', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'venuePayoutInfo/v1'), info));
  await assertSucceeds(getDoc(doc(dbAs('owner'), 'venuePayoutInfo/v1')));
});
test('other owners and players cannot read payment details', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'venuePayoutInfo/v1'), info));
  await assertFails(getDoc(doc(dbAs('otherOwner'), 'venuePayoutInfo/v1')));
  await assertFails(getDoc(doc(dbAs('player'), 'venuePayoutInfo/v1')));
});

// ── Payout requests ────────────────────────────────────────────────────────
const req = (over = {}) => ({ venueId: 'v1', venueName: 'Smash', requestedBy: 'owner', requestedByName: 'O', amount: 500, status: 'pending', note: '', createdAt: serverTimestamp(), ...over });
test('venue owner can request a payout for their venue', () =>
  assertSucceeds(setDoc(doc(dbAs('owner'), 'payoutRequests/r1'), req())));
test('owner cannot request for another venue', () =>
  assertFails(setDoc(doc(dbAs('otherOwner'), 'payoutRequests/r1'), req({ requestedBy: 'otherOwner' }))));
test('owner cannot create an already-paid request', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'payoutRequests/r1'), req({ status: 'paid' }))));
test('owner cannot request zero', () =>
  assertFails(setDoc(doc(dbAs('owner'), 'payoutRequests/r1'), req({ amount: 0 }))));
test('owner cannot mark their own request paid', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'payoutRequests/r1'), req()));
  await assertFails(updateDoc(doc(dbAs('owner'), 'payoutRequests/r1'), { status: 'paid' }));
});
test('admin marks a request paid while recording the payout', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'payoutRequests/r1'), req()));
  const db = dbAs('boss');
  const batch = writeBatch(db);
  batch.update(doc(db, 'payoutRequests/r1'), { status: 'paid', payoutId: 'p9', resolvedAt: serverTimestamp() });
  batch.set(doc(db, 'payouts/p9'), payout());
  await assertSucceeds(batch.commit());
});
test('owner can list their venue\'s requests', () =>
  assertSucceeds(getDocs(query(collection(dbAs('owner'), 'payoutRequests'), where('venueId', '==', 'v1')))));
test('players cannot list payout requests', () =>
  assertFails(getDocs(query(collection(dbAs('player'), 'payoutRequests'), where('venueId', '==', 'v1')))));

// ── Slot alerts ("notify me when it's free") ──────────────────────────────
const alert = (over = {}) => ({ userId: 'player', venueId: 'v1', courtId: 'c1', date: '2026-12-01', slotId: 'c1_2026-12-01_1800', createdAt: serverTimestamp(), ...over });
const alertPath = 'slotAlerts/player_v1_c1_2026-12-01_1800';
test('player can turn on an alert for a taken slot', () =>
  assertSucceeds(setDoc(doc(dbAs('player'), alertPath), alert())));
test('player cannot create an alert for someone else', () =>
  assertFails(setDoc(doc(dbAs('otherOwner'), alertPath), alert())));
test('alert id must match the player, venue and slot', () =>
  assertFails(setDoc(doc(dbAs('player'), 'slotAlerts/player_v1_other'), alert())));
test('player can list and delete their own alerts', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), alertPath), alert()));
  const db = dbAs('player');
  await assertSucceeds(getDocs(query(collection(db, 'slotAlerts'), where('userId', '==', 'player'), where('venueId', '==', 'v1'), where('date', '==', '2026-12-01'))));
  await assertSucceeds(deleteDoc(doc(db, alertPath)));
});
test('others cannot read or delete a player\'s alert', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), alertPath), alert()));
  await assertFails(getDoc(doc(dbAs('owner'), alertPath)));
  await assertFails(deleteDoc(doc(dbAs('owner'), alertPath)));
});

// ── Discount codes ────────────────────────────────────────────────────────
const code = (over = {}) => ({ code: 'WELCOME20', type: 'percent', value: 20, maxUses: 10, usedCount: 0, expiresAt: null, venueIds: [], active: true, createdAt: Timestamp.now(), ...over });
const seedCode = (over = {}) => env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'discountCodes/WELCOME20'), code(over)));
// Court 400 → venue half 200 + fee 30 = 230 in the app; 20% off = 46.
const discounted = (over = {}) => ({ ...pending, id: 'nb', totalPrice: 400, venueShare: 200, appFee: 30, cashDueAmount: 200,
  depositAmount: 184, discountCode: 'WELCOME20', discountAmount: 46, ...over });
// Mirrors BookingService.confirmBooking: count the use + create the booking together.
function bookWithCode(db, booking = discounted()) {
  const batch = writeBatch(db);
  batch.update(doc(db, 'discountCodes/WELCOME20'), { usedCount: 1 });
  batch.set(doc(db, 'bookings/nb'), booking);
  return batch.commit();
}

test('admin can create a discount code', () =>
  assertSucceeds(setDoc(doc(dbAs('boss'), 'discountCodes/WELCOME20'), code())));
test('players cannot create discount codes', () =>
  assertFails(setDoc(doc(dbAs('player'), 'discountCodes/WELCOME20'), code())));
test('players can look up a code but not list them', async () => {
  await seedCode();
  await assertSucceeds(getDoc(doc(dbAs('player'), 'discountCodes/WELCOME20')));
  await assertFails(getDocs(collection(dbAs('player'), 'discountCodes')));
});
test('player books with a valid code (use counted in the same write)', async () => {
  await seedCode();
  await assertSucceeds(bookWithCode(dbAs('player')));
});
test('a discount without counting the use is refused', async () => {
  await seedCode();
  await assertFails(setDoc(doc(dbAs('player'), 'bookings/nb'), discounted()));
});
test('a discount bigger than the code allows is refused', async () => {
  await seedCode();
  await assertFails(bookWithCode(dbAs('player'), discounted({ discountAmount: 100, depositAmount: 130 })));
});
test('paying less than the discount allows is refused', async () => {
  await seedCode();
  await assertFails(bookWithCode(dbAs('player'), discounted({ depositAmount: 50 })));
});
test('a code limited to other venues is refused', async () => {
  await seedCode({ venueIds: ['v2'] });
  await assertFails(bookWithCode(dbAs('player')));
});
test('a used-up, paused or expired code cannot be used', async () => {
  await seedCode({ usedCount: 10 });
  const db = dbAs('player');
  const batch = writeBatch(db);
  batch.update(doc(db, 'discountCodes/WELCOME20'), { usedCount: 11 });
  batch.set(doc(db, 'bookings/nb'), discounted());
  await assertFails(batch.commit());
  await seedCode({ active: false });
  await assertFails(bookWithCode(dbAs('player')));
  await seedCode({ expiresAt: Timestamp.fromDate(new Date(Date.now() - 60000)) });
  await assertFails(bookWithCode(dbAs('player')));
});
test('players cannot change a code\'s settings', async () => {
  await seedCode();
  await assertFails(updateDoc(doc(dbAs('player'), 'discountCodes/WELCOME20'), { value: 100 }));
});
test('a booking claiming a discount without a code is refused', () =>
  assertFails(setDoc(doc(dbAs('player'), 'bookings/nb'), { ...pending, discountAmount: 50 })));
test('a normal booking without a code still works', () =>
  assertSucceeds(setDoc(doc(dbAs('player'), 'bookings/nb'), { ...pending })));
