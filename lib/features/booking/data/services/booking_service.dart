import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/features/auth/data/models/user_model.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/data/models/time_slot_model.dart';
import 'package:padel/features/venues/data/models/court_model.dart';
import 'package:uuid/uuid.dart';
import 'package:padel/features/booking/domain/booking_pricing.dart';
import 'package:padel/features/discounts/data/models/discount_code.dart';
import 'package:padel/features/discounts/data/services/discount_service.dart';

class BookingService {
  final FirebaseFirestore _db;
  static const _uuid = Uuid();
  static final _dateFmt = DateFormat('yyyy-MM-dd');

  BookingService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  Stream<List<TimeSlotModel>> getSlotsStream(String venueId, String courtId, DateTime date) {
    final dateStr = _dateFmt.format(date);
    return _db
        .collection(AppConstants.venuesCollection)
        .doc(venueId)
        .collection(AppConstants.courtsSubcollection)
        .doc(courtId)
        .collection(AppConstants.slotsSubcollection)
        .doc(dateStr)
        .collection('times')
        .orderBy('startTime')
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => TimeSlotModel.fromJson({...d.data(), 'id': d.id}))
            .toList());
  }

  /// One-shot fetch of every court's slots for [date], keyed by courtId —
  /// used to render the courts x time grid. A snapshot rather than a live
  /// stream is enough here since this only drives browsing/picking; the
  /// actual hold still re-validates availability atomically server-side.
  Future<Map<String, List<TimeSlotModel>>> getVenueSlotsForDate({
    required String venueId,
    required List<CourtModel> courts,
    required DateTime date,
    required int openingHour,
    required int closingHour,
  }) async {
    await Future.wait(courts.map((court) => generateSlotsForDay(
          venueId: venueId,
          courtId: court.id,
          court: court,
          date: date,
          openingHour: openingHour,
          closingHour: closingHour,
        )));

    final dateStr = _dateFmt.format(date);
    final result = <String, List<TimeSlotModel>>{};
    await Future.wait(courts.map((court) async {
      final snap = await _db
          .collection(AppConstants.venuesCollection)
          .doc(venueId)
          .collection(AppConstants.courtsSubcollection)
          .doc(court.id)
          .collection(AppConstants.slotsSubcollection)
          .doc(dateStr)
          .collection('times')
          .orderBy('startTime')
          .get();
      result[court.id] = snap.docs
          .map((d) => TimeSlotModel.fromJson({...d.data(), 'id': d.id}))
          .toList();
    }));
    return result;
  }

  /// Checks if a date is in the court's blocked dates list.
  Future<bool> isDateBlocked({
    required String venueId,
    required String courtId,
    required String dateStr,
  }) async {
    final courtDoc = await _db
        .collection(AppConstants.venuesCollection)
        .doc(venueId)
        .collection(AppConstants.courtsSubcollection)
        .doc(courtId)
        .get();

    if (!courtDoc.exists) return false;
    final blockedDates = List<String>.from(courtDoc.data()?['blockedDates'] as List? ?? []);
    return blockedDates.contains(dateStr);
  }

  /// Whether [userId] already has an active (upcoming) booking at [venueId]
  /// on [dateStr] that overlaps [startTime]..[endTime] on a *different*
  /// court. Same-court overlaps can't happen — the slot-hold mechanism
  /// already prevents that — this only stops a user holding two different
  /// courts at the same club for the same time.
  Future<bool> hasOverlappingBookingAtVenue({
    required String userId,
    required String venueId,
    required String courtId,
    required String dateStr,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    final snap = await _db
        .collection(AppConstants.bookingsCollection)
        .where('userId', isEqualTo: userId)
        .where('venueId', isEqualTo: venueId)
        .where('date', isEqualTo: dateStr)
        .where('status', isEqualTo: AppConstants.bookingUpcoming)
        .get();

    for (final doc in snap.docs) {
      final data = doc.data();
      if (data['courtId'] == courtId) continue;
      final existingStart = (data['startTime'] as Timestamp?)?.toDate();
      final existingEnd = (data['endTime'] as Timestamp?)?.toDate();
      if (existingStart == null || existingEnd == null) continue;
      if (startTime.isBefore(existingEnd) && endTime.isAfter(existingStart)) {
        return true;
      }
    }
    return false;
  }

  /// Generates slot documents for a court on a given date if they don't exist.
  /// Respects blockedDates — will not generate slots for blocked dates.
  Future<void> generateSlotsForDay({
    required String venueId,
    required String courtId,
    required CourtModel court,
    required DateTime date,
    required int openingHour,
    required int closingHour,
    int durationMinutes = 30,
  }) async {
    final dateStr = _dateFmt.format(date);

    // Check if date is blocked
    final blocked = await isDateBlocked(venueId: venueId, courtId: courtId, dateStr: dateStr);
    if (blocked) return;

    final slotsRef = _db
        .collection(AppConstants.venuesCollection)
        .doc(venueId)
        .collection(AppConstants.courtsSubcollection)
        .doc(courtId)
        .collection(AppConstants.slotsSubcollection)
        .doc(dateStr)
        .collection('times');

    final existing = await slotsRef.limit(1).get();
    if (existing.docs.isNotEmpty) return;

    final batch = _db.batch();
    var current = DateTime(date.year, date.month, date.day, openingHour);
    final end = DateTime(date.year, date.month, date.day, closingHour);

    while (current.add(Duration(minutes: durationMinutes)).compareTo(end) <= 0) {
      final slotEnd = current.add(Duration(minutes: durationMinutes));
      final slotId = '${courtId}_${dateStr}_${DateFormat('HHmm').format(current)}';
      final isPeak = court.isPeak(current.hour);
      final price = isPeak ? court.peakHourPrice : court.offPeakPrice;

      final slot = TimeSlotModel(
        id: slotId,
        courtId: courtId,
        venueId: venueId,
        date: dateStr,
        startTime: current,
        endTime: slotEnd,
        durationMinutes: durationMinutes,
        status: SlotStatus.available,
        price: price * (durationMinutes / 60),
        isPeakHour: isPeak,
      );

      batch.set(slotsRef.doc(slotId), slot.toJson());
      current = slotEnd;
    }

    await batch.commit();
  }

  /// Atomically holds a slot for 5 minutes. Returns true if successful.
  Future<bool> holdSlot({
    required String venueId,
    required String courtId,
    required String date,
    required String slotId,
    required String userId,
  }) async {
    final slotRef = _db
        .collection(AppConstants.venuesCollection)
        .doc(venueId)
        .collection(AppConstants.courtsSubcollection)
        .doc(courtId)
        .collection(AppConstants.slotsSubcollection)
        .doc(date)
        .collection('times')
        .doc(slotId);

    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(slotRef);
        if (!snap.exists) throw Exception('Slot not found');

        final slot = TimeSlotModel.fromJson(snap.data()!);

        if (slot.status == SlotStatus.held && slot.heldBy != userId) {
          final now = DateTime.now();
          if (slot.heldUntil != null && slot.heldUntil!.isAfter(now)) {
            throw Exception('Slot is currently held by another user');
          }
        }

        if (slot.status == SlotStatus.booked) {
          throw Exception('Slot is already booked');
        }

        if (slot.status == SlotStatus.maintenance) {
          throw Exception('Slot is blocked for maintenance');
        }

        tx.update(slotRef, {
          'status': AppConstants.statusHeld,
          'heldBy': userId,
          'heldUntil': Timestamp.fromDate(
            DateTime.now().add(Duration(minutes: AppConstants.slotHoldMinutes)),
          ),
        });
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Atomically holds multiple slots in one transaction. This keeps a
  /// multi-slot booking all-or-nothing without paying one network round trip
  /// per selected slot.
  Future<bool> holdSlots({
    required List<TimeSlotModel> slots,
    required String userId,
  }) async {
    if (slots.isEmpty) return false;

    final slotRefs = slots
        .map((slot) => _db
            .collection(AppConstants.venuesCollection)
            .doc(slot.venueId)
            .collection(AppConstants.courtsSubcollection)
            .doc(slot.courtId)
            .collection(AppConstants.slotsSubcollection)
            .doc(slot.date)
            .collection('times')
            .doc(slot.id))
        .toList();

    try {
      await _db.runTransaction((tx) async {
        final snapshots = await Future.wait(slotRefs.map(tx.get));
        final now = DateTime.now();
        final heldUntil = Timestamp.fromDate(
          now.add(Duration(minutes: AppConstants.slotHoldMinutes)),
        );

        for (final snapshot in snapshots) {
          if (!snapshot.exists) throw Exception('Slot not found');
          final slot = TimeSlotModel.fromJson(snapshot.data()!);

          if (slot.status == SlotStatus.held && slot.heldBy != userId) {
            if (slot.heldUntil != null && slot.heldUntil!.isAfter(now)) {
              throw Exception('Slot is currently held by another user');
            }
          }

          if (slot.status == SlotStatus.booked) {
            throw Exception('Slot is already booked');
          }

          if (slot.status == SlotStatus.maintenance) {
            throw Exception('Slot is blocked for maintenance');
          }
        }

        for (final slotRef in slotRefs) {
          tx.update(slotRef, {
            'status': AppConstants.statusHeld,
            'heldBy': userId,
            'heldUntil': heldUntil,
          });
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Atomically confirms a booking by converting one or more held, consecutive
  /// slots into a single booking.
  ///
  /// The player pays half the court price + Malaaby's fee in the app
  /// (`depositAmount`) and the other half in cash at the venue
  /// (`cashDueAmount`) — see [BookingPricing]. For manual transfer methods
  /// (Vodafone Cash / Fawry / InstaPay) a screenshot of the transfer is
  /// required and the deposit sits as `pending_verification` until an admin
  /// approves/rejects it via [verifyPayment].
  ///
  /// A [discountCode] takes money off the in-app payment (Malaaby pays for
  /// it). The code is re-checked and its use counted in the same transaction
  /// as the booking. If the discount covers everything, no payment or
  /// screenshot is needed and the booking is confirmed straight away.
  Future<BookingModel> confirmBooking({
    required String venueId,
    required String courtId,
    required List<TimeSlotModel> slots,
    required String userId,
    required String venueName,
    required String courtName,
    String paymentMethod = 'card',
    String? paymentProofUrl,
    String? discountCode,
  }) async {
    final bookingId = _uuid.v4();
    final slotRefs = slots
        .map((slot) => _db
            .collection(AppConstants.venuesCollection)
            .doc(venueId)
            .collection(AppConstants.courtsSubcollection)
            .doc(courtId)
            .collection(AppConstants.slotsSubcollection)
            .doc(slot.date)
            .collection('times')
            .doc(slot.id))
        .toList();

    final bookingRef = _db.collection(AppConstants.bookingsCollection).doc(bookingId);

    final finalPrice = slots.fold(0.0, (sum, s) => sum + s.price);
    final durationMinutes = slots.fold(0, (sum, s) => sum + s.durationMinutes);
    final pricing = BookingPricing.calculate(
      courtPrice: finalPrice,
      durationMinutes: durationMinutes,
    );

    // Discount: checked now for the amounts, and again inside the transaction.
    final codeId = discountCode == null ? '' : DiscountCode.normalize(discountCode);
    final codeRef = codeId.isEmpty ? null : _db.collection(DiscountService.collection).doc(codeId);
    double discount = 0;
    if (codeRef != null) {
      final snap = await codeRef.get();
      if (!snap.exists) throw Exception('That discount code does not exist.');
      final code = DiscountCode.fromJson(snap.data()!);
      final problem = code.problemFor(venueId, DateTime.now());
      if (problem != null) throw Exception(problem);
      discount = code.discountOn(pricing.payOnline);
    }
    final depositAmount = pricing.payOnlineAfter(discount);
    final nothingToPay = depositAmount <= 0;

    final isManualMethod = !nothingToPay && AppConstants.manualPaymentMethods.contains(paymentMethod);
    if (isManualMethod && (paymentProofUrl == null || paymentProofUrl.isEmpty)) {
      throw Exception('Payment proof screenshot is required for this payment method.');
    }
    final usesWallet = !nothingToPay && paymentMethod == AppConstants.paymentWallet;

    final booking = BookingModel(
      id: bookingId,
      userId: userId,
      courtId: courtId,
      venueId: venueId,
      venueName: venueName,
      courtName: courtName,
      slotIds: slots.map((s) => s.id).toList(),
      date: slots.first.date,
      startTime: slots.first.startTime,
      endTime: slots.last.endTime,
      durationMinutes: durationMinutes,
      totalPrice: finalPrice,
      depositAmount: depositAmount,
      cashDueAmount: pricing.cashAtVenue,
      appFee: pricing.appFee,
      venueShare: pricing.venueShare,
      discountCode: codeRef == null ? null : codeId,
      discountAmount: discount,
      paymentMethod: nothingToPay ? 'discount' : paymentMethod,
      paymentStatus: isManualMethod ? AppConstants.paymentPending : AppConstants.paymentPaid,
      paymentProofUrl: isManualMethod ? paymentProofUrl : null,
      createdAt: DateTime.now(),
    );

    if (usesWallet) {
      final userDoc = await _db.collection(AppConstants.usersCollection).doc(userId).get();
      final walletBalance = (userDoc.data()?['walletBalance'] as num?)?.toDouble() ?? 0.0;
      if (walletBalance < depositAmount) {
        throw Exception('Insufficient wallet balance for the deposit');
      }
    }

    await _db.runTransaction((tx) async {
      // Firestore transactions require all reads before any writes.
      final snaps = await Future.wait(slotRefs.map((ref) => tx.get(ref)));
      final codeSnap = codeRef == null ? null : await tx.get(codeRef);
      for (final snap in snaps) {
        if (!snap.exists) throw Exception('Slot not found');
        final currentSlot = TimeSlotModel.fromJson(snap.data()!);
        if (currentSlot.status != SlotStatus.held || currentSlot.heldBy != userId) {
          throw Exception('Slot hold expired or was taken');
        }
      }
      if (codeSnap != null) {
        if (!codeSnap.exists) throw Exception('That discount code does not exist.');
        final problem = DiscountCode.fromJson(codeSnap.data()!).problemFor(venueId, DateTime.now());
        if (problem != null) throw Exception(problem);
        tx.update(codeRef!, {'usedCount': FieldValue.increment(1)});
      }

      for (final ref in slotRefs) {
        tx.update(ref, {
          'status': AppConstants.statusBooked,
          'bookingId': bookingId,
          'heldBy': null,
          'heldUntil': null,
        });
      }

      tx.set(bookingRef, booking.toJson());
    });

    // If paying by wallet, only the deposit is deducted now — the rest is cash.
    if (usesWallet) {
      await _db.collection(AppConstants.usersCollection).doc(userId).update({
        'walletBalance': FieldValue.increment(-depositAmount),
      });
    }

    return booking;
  }

  /// Admin approves or rejects a manual-payment deposit proof.
  ///
  /// Approved: deposit status becomes `paid`, booking stands.
  /// Rejected: booking is cancelled, its slots are released back to
  /// `available`, and a wallet-paid deposit (shouldn't normally happen for
  /// manual methods, but defensive) is refunded.
  Future<void> verifyPayment({
    required String bookingId,
    required bool approved,
  }) async {
    final bookingRef = _db.collection(AppConstants.bookingsCollection).doc(bookingId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(bookingRef);
      if (!snap.exists) throw Exception('Booking not found');
      final booking = BookingModel.fromJson({...snap.data()!, 'id': snap.id});
      final codeRef = booking.discountCode == null
          ? null
          : _db.collection(DiscountService.collection).doc(booking.discountCode);
      final codeExists = !approved && codeRef != null && (await tx.get(codeRef)).exists;

      final notificationRef = _db.collection('notifications').doc();

      if (approved) {
        tx.update(bookingRef, {'paymentStatus': AppConstants.paymentPaid});
        tx.set(notificationRef, {
          'userId': booking.userId,
          'title': 'Payment approved',
        'type': 'payment_approved',
        'route': '/bookings?booking=${booking.id}',
          'message':
              'Your deposit for ${booking.courtName} was approved. Your booking is confirmed.',
          'read': false,
          'bookingId': booking.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return;
      }

      tx.update(bookingRef, {
        'paymentStatus': AppConstants.paymentRejected,
        'status': AppConstants.bookingCancelled,
        'cancelledAt': Timestamp.fromDate(DateTime.now()),
      });
      // A rejected booking gives its discount-code use back.
      if (codeExists) tx.update(codeRef, {'usedCount': FieldValue.increment(-1)});
      tx.set(notificationRef, {
        'userId': booking.userId,
        'title': 'Payment rejected',
        'type': 'payment_rejected',
        'route': '/bookings?booking=${booking.id}',
        'message':
            'Your deposit proof for ${booking.courtName} was rejected and the booking was cancelled.',
        'read': false,
        'bookingId': booking.id,
        'createdAt': FieldValue.serverTimestamp(),
      });

      for (final slotId in booking.slotIds) {
        final slotRef = _db
            .collection(AppConstants.venuesCollection)
            .doc(booking.venueId)
            .collection(AppConstants.courtsSubcollection)
            .doc(booking.courtId)
            .collection(AppConstants.slotsSubcollection)
            .doc(booking.date)
            .collection('times')
            .doc(slotId);
        tx.update(slotRef, {
          'status': AppConstants.statusAvailable,
          'bookingId': null,
        });
      }

      if (booking.paymentMethod == AppConstants.paymentWallet) {
        final userRef = _db.collection(AppConstants.usersCollection).doc(booking.userId);
        tx.update(userRef, {
          'walletBalance': FieldValue.increment(booking.depositAmount),
        });
      }
    });
  }

  /// Live view of one booking (venue booking details sheet).
  Stream<BookingModel?> bookingStream(String bookingId) {
    return _db.collection(AppConstants.bookingsCollection).doc(bookingId).snapshots().map(
          (d) => d.exists ? BookingModel.fromJson({...d.data()!, 'id': d.id}) : null,
        );
  }

  /// Every deposit waiting for review, soonest game first. Only Malaaby
  /// admins review payments; everyone else gets an empty list.
  Stream<List<BookingModel>> pendingPaymentsFor(UserModel user) {
    if (!user.isAdmin) return Stream.value(const []);
    final queries = <Query<Map<String, dynamic>>>[
      _db
          .collection(AppConstants.bookingsCollection)
          .where('paymentStatus', isEqualTo: AppConstants.paymentPending),
    ];

    // Merge the live results of every query into one de-duplicated list.
    late final StreamController<List<BookingModel>> controller;
    final latest = List<List<BookingModel>?>.filled(queries.length, null);
    final subs = <StreamSubscription<dynamic>>[];
    void emit() {
      if (latest.any((l) => l == null)) return;
      final byId = <String, BookingModel>{
        for (final list in latest) for (final b in list!) b.id: b,
      };
      final merged = byId.values
          .where((b) => b.status != BookingStatus.cancelled)
          .toList()
        ..sort((a, b) => a.startTime.compareTo(b.startTime));
      controller.add(merged);
    }

    controller = StreamController<List<BookingModel>>(
      onListen: () {
        for (var i = 0; i < queries.length; i++) {
          subs.add(queries[i].snapshots().listen(
            (snap) {
              latest[i] = [
                for (final d in snap.docs) BookingModel.fromJson({...d.data(), 'id': d.id}),
              ];
              emit();
            },
            onError: controller.addError,
          ));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }

  /// Bookings across a venue awaiting manual-payment proof review.
  Stream<List<BookingModel>> pendingPaymentBookings(String venueId) {
    return _db
        .collection(AppConstants.bookingsCollection)
        .where('venueId', isEqualTo: venueId)
        .where('paymentStatus', isEqualTo: AppConstants.paymentPending)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => BookingModel.fromJson({...d.data(), 'id': d.id}))
            .toList());
  }

  Future<void> releaseHold({
    required String venueId,
    required String courtId,
    required String date,
    required String slotId,
    required String userId,
  }) async {
    final slotRef = _db
        .collection(AppConstants.venuesCollection)
        .doc(venueId)
        .collection(AppConstants.courtsSubcollection)
        .doc(courtId)
        .collection(AppConstants.slotsSubcollection)
        .doc(date)
        .collection('times')
        .doc(slotId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(slotRef);
      if (!snap.exists) return;
      final slot = TimeSlotModel.fromJson(snap.data()!);
      if (slot.heldBy == userId) {
        tx.update(slotRef, {
          'status': AppConstants.statusAvailable,
          'heldBy': null,
          'heldUntil': null,
        });
      }
    });
  }

  /// Cancels [bookingId] and frees its slots. Returns the amount refunded
  /// to the player's wallet (0 when not eligible).
  ///
  /// Refund policy: cancelling 6+ hours before the game refunds what the
  /// player paid in the app except Malaaby's booking fee — i.e. the half of
  /// the court price ([BookingModel.venueShare]). Deposits that were never
  /// confirmed as received (pending / rejected) are not refunded.
  Future<double> cancelBooking(String bookingId) async {
    final bookingRef = _db.collection(AppConstants.bookingsCollection).doc(bookingId);

    return _db.runTransaction<double>((tx) async {
      // Firestore transactions require all reads before any writes.
      final snap = await tx.get(bookingRef);
      if (!snap.exists) throw Exception('Booking not found');

      final booking = BookingModel.fromJson(snap.data()!);
      if (booking.status == BookingStatus.cancelled) {
        throw Exception('This booking is already cancelled.');
      }
      final hoursUntilBooking = booking.startTime.difference(DateTime.now()).inHours;
      final refundAmount = hoursUntilBooking >= 6 &&
              booking.paymentStatus == AppConstants.paymentPaid
          ? booking.venueShare.clamp(0.0, booking.depositAmount).toDouble()
          : 0.0;

      final userRef = _db.collection(AppConstants.usersCollection).doc(booking.userId);
      final userSnap = refundAmount > 0 ? await tx.get(userRef) : null;

      tx.update(bookingRef, {
        'status': AppConstants.bookingCancelled,
        'cancelledAt': Timestamp.fromDate(DateTime.now()),
      });

      for (final slotId in booking.slotIds) {
        tx.update(
          _db
              .collection(AppConstants.venuesCollection)
              .doc(booking.venueId)
              .collection(AppConstants.courtsSubcollection)
              .doc(booking.courtId)
              .collection(AppConstants.slotsSubcollection)
              .doc(booking.date)
              .collection('times')
              .doc(slotId),
          {'status': AppConstants.statusAvailable, 'bookingId': null},
        );
      }

      if (refundAmount > 0 && userSnap != null && userSnap.exists) {
        tx.update(userRef, {'walletBalance': FieldValue.increment(refundAmount)});
        return refundAmount;
      }
      return 0.0;
    });
  }

  Stream<List<BookingModel>> getUserBookingsStream(String userId) {
    return _db
        .collection(AppConstants.bookingsCollection)
        .where('userId', isEqualTo: userId)
        .orderBy('startTime', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => BookingModel.fromJson({...d.data(), 'id': d.id}))
            .toList());
  }

  Stream<List<BookingModel>> getVenueBookingsStream(String venueId, DateTime date) {
    final dateStr = _dateFmt.format(date);
    return _db
        .collection(AppConstants.bookingsCollection)
        .where('venueId', isEqualTo: venueId)
        .where('date', isEqualTo: dateStr)
        .orderBy('startTime')
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => BookingModel.fromJson({...d.data(), 'id': d.id}))
            .toList());
  }

  /// Checks whether a user has already submitted a review for a specific booking.
  Future<bool> hasReviewForBooking(String bookingId, String userId) async {
    final snap = await _db
        .collection(AppConstants.reviewsCollection)
        .where('bookingId', isEqualTo: bookingId)
        .where('userId', isEqualTo: userId)
        .limit(1)
        .get();
    return snap.docs.isNotEmpty;
  }
}
