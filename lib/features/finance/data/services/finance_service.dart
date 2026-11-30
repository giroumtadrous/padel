import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/finance/data/models/payout_model.dart';

/// Reads what the finance dashboards need and records payouts.
///
/// Venue owners may only read their own venues' bookings and payouts
/// (Firestore rules), so every owner query filters on a single venueId.
class FinanceService {
  final FirebaseFirestore _db;

  FinanceService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _payouts => _db.collection('payouts');
  CollectionReference<Map<String, dynamic>> get _payoutInfo => _db.collection('venuePayoutInfo');
  CollectionReference<Map<String, dynamic>> get _requests => _db.collection('payoutRequests');

  // ── Payment details per venue ────────────────────────────────────────────

  /// venueId → how to pay that venue. All venues (admins) when null.
  Future<Map<String, PayoutInfo>> payoutInfo([List<String>? venueIds]) async {
    if (venueIds == null) {
      final snap = await _payoutInfo.get();
      return {for (final d in snap.docs) d.id: PayoutInfo.fromJson(d.data())};
    }
    final docs = await Future.wait(venueIds.map((id) => _payoutInfo.doc(id).get()));
    return {
      for (final d in docs)
        if (d.exists) d.id: PayoutInfo.fromJson(d.data()!),
    };
  }

  Future<void> savePayoutInfo(String venueId, PayoutInfo info) =>
      _payoutInfo.doc(venueId).set({...info.toJson(), 'updatedAt': FieldValue.serverTimestamp()});

  // ── Payout requests (venue owner → Malaaby) ──────────────────────────────

  Future<List<PayoutRequest>> payoutRequests([List<String>? venueIds]) async {
    final snaps = venueIds == null
        ? [await _requests.get()]
        : await Future.wait(venueIds.map((id) => _requests.where('venueId', isEqualTo: id).get()));
    final list = [
      for (final snap in snaps)
        for (final d in snap.docs) PayoutRequest.fromJson({...d.data(), 'id': d.id}),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// Owner asks for their balance. Malaaby admins are notified (Cloud Function).
  Future<void> requestPayout({
    required String venueId,
    required String venueName,
    required double amount,
    required String uid,
    required String name,
    String note = '',
  }) async {
    if (amount <= 0) throw Exception('There is nothing to request yet.');
    await _requests.add({
      'venueId': venueId,
      'venueName': venueName,
      'requestedBy': uid,
      'requestedByName': name,
      'amount': amount,
      'status': PayoutRequest.pending,
      'note': note.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// venueId → venue name. All venues when [venueIds] is null.
  Future<Map<String, String>> venueNames([List<String>? venueIds]) async {
    final col = _db.collection(AppConstants.venuesCollection);
    if (venueIds == null) {
      final snap = await col.get();
      return {for (final d in snap.docs) d.id: d.data()['name'] as String? ?? d.id};
    }
    final docs = await Future.wait(venueIds.map((id) => col.doc(id).get()));
    return {
      for (final d in docs)
        if (d.exists) d.id: d.data()?['name'] as String? ?? d.id,
    };
  }

  /// Bookings for the given venues, or every booking (admins) when null.
  Future<List<BookingModel>> bookings([List<String>? venueIds]) async {
    final col = _db.collection(AppConstants.bookingsCollection);
    final snaps = venueIds == null
        ? [await col.get()]
        : await Future.wait(venueIds.map((id) => col.where('venueId', isEqualTo: id).get()));
    return [
      for (final snap in snaps)
        for (final d in snap.docs) BookingModel.fromJson({...d.data(), 'id': d.id}),
    ];
  }

  /// Payouts for the given venues, or all payouts (admins) when null.
  Future<List<PayoutModel>> payouts([List<String>? venueIds]) async {
    final snaps = venueIds == null
        ? [await _payouts.get()]
        : await Future.wait(venueIds.map((id) => _payouts.where('venueId', isEqualTo: id).get()));
    return [
      for (final snap in snaps)
        for (final d in snap.docs) PayoutModel.fromJson({...d.data(), 'id': d.id}),
    ];
  }

  /// Records money sent to a venue and notifies its owners (the Cloud
  /// Function turns the notification into a push).
  Future<void> recordPayout({
    required String venueId,
    required String venueName,
    required double amount,
    required String method,
    required String note,
    required String adminUid,
    List<String> settlesRequestIds = const [],
  }) async {
    if (amount <= 0) throw Exception('Enter an amount greater than 0.');

    final venue = await _db.collection(AppConstants.venuesCollection).doc(venueId).get();
    final data = venue.data() ?? const <String, dynamic>{};
    final owners = <String>{
      ...List<String>.from(data['venueOwnerIds'] as List? ?? const []),
      if (data['venueOwnerId'] is String) data['venueOwnerId'] as String,
    };

    final batch = _db.batch();
    final payoutRef = _payouts.doc();
    // The owner's open requests for this venue are now paid.
    for (final id in settlesRequestIds) {
      batch.update(_requests.doc(id), {
        'status': PayoutRequest.paid,
        'payoutId': payoutRef.id,
        'resolvedAt': FieldValue.serverTimestamp(),
      });
    }
    batch.set(payoutRef, {
      'venueId': venueId,
      'venueName': venueName,
      'amount': amount,
      'method': method,
      'note': note.trim(),
      'createdBy': adminUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    for (final ownerId in owners) {
      batch.set(_db.collection('notifications').doc(), {
        'userId': ownerId,
        'title': 'Payout sent 💸',
        'message': 'Malaaby sent you EGP ${amount.toStringAsFixed(0)} via $method for $venueName.',
        'type': 'payout',
        'route': '/admin',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}
