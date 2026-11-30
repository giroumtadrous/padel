import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:padel/features/booking/data/models/time_slot_model.dart';

/// "Notify me when this slot is free" — one document per player per taken
/// slot in `slotAlerts`. A Cloud Function watches the slots and, when one
/// becomes available again, notifies everyone waiting and deletes the alerts.
class SlotAlertService {
  final FirebaseFirestore _db;
  SlotAlertService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  static const collection = 'slotAlerts';

  static String docId(String uid, String venueId, String slotId) => '${uid}_${venueId}_$slotId';

  /// Slot ids on [date] (yyyy-MM-dd) at [venueId] the player is waiting for.
  Future<Set<String>> watchedSlotIds({
    required String uid,
    required String venueId,
    required String date,
  }) async {
    final snap = await _db
        .collection(collection)
        .where('userId', isEqualTo: uid)
        .where('venueId', isEqualTo: venueId)
        .where('date', isEqualTo: date)
        .get();
    return {for (final d in snap.docs) d.data()['slotId'] as String? ?? ''};
  }

  Future<void> watch({
    required String uid,
    required TimeSlotModel slot,
    required String venueName,
    required String courtName,
  }) {
    return _db.collection(collection).doc(docId(uid, slot.venueId, slot.id)).set({
      'userId': uid,
      'venueId': slot.venueId,
      'courtId': slot.courtId,
      'date': slot.date,
      'slotId': slot.id,
      'startTime': Timestamp.fromDate(slot.startTime),
      'venueName': venueName,
      'courtName': courtName,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unwatch({required String uid, required String venueId, required String slotId}) {
    return _db.collection(collection).doc(docId(uid, venueId, slotId)).delete();
  }
}
