import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:padel/features/discounts/data/models/discount_code.dart';

/// Discount codes: admins manage them; players look one up by name.
/// Using a code (counting the use) happens inside the booking transaction —
/// see BookingService.confirmBooking.
class DiscountService {
  final FirebaseFirestore _db;
  DiscountService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  static const collection = 'discountCodes';
  CollectionReference<Map<String, dynamic>> get _codes => _db.collection(collection);

  /// The code, or null if it doesn't exist.
  Future<DiscountCode?> find(String input) async {
    final code = DiscountCode.normalize(input);
    if (code.isEmpty) return null;
    final snap = await _codes.doc(code).get();
    return snap.exists ? DiscountCode.fromJson(snap.data()!) : null;
  }

  /// All codes, newest first (admins only).
  Stream<List<DiscountCode>> watchAll() => _codes.snapshots().map((s) =>
      s.docs.map((d) => DiscountCode.fromJson(d.data())).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  /// Creates a code. Fails if the name is already taken.
  Future<void> create(DiscountCode code) async {
    final ref = _codes.doc(code.code);
    await _db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) throw Exception('The code ${code.code} already exists.');
      tx.set(ref, {...code.toJson(), 'createdAt': FieldValue.serverTimestamp()});
    });
  }

  /// Edits a code's settings (keeps its use count).
  Future<void> update(DiscountCode code) {
    final data = code.toJson()
      ..remove('usedCount')
      ..remove('createdAt');
    return _codes.doc(code.code).update(data);
  }

  Future<void> setActive(String code, bool active) => _codes.doc(code).update({'active': active});

  Future<void> delete(String code) => _codes.doc(code).delete();
}
