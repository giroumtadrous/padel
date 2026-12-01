import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:padel/core/constants/app_constants.dart';

enum BookingStatus { upcoming, completed, cancelled }

BookingStatus bookingStatusFromString(String s) {
  switch (s) {
    case AppConstants.bookingCompleted:
      return BookingStatus.completed;
    case AppConstants.bookingCancelled:
      return BookingStatus.cancelled;
    default:
      return BookingStatus.upcoming;
  }
}

String bookingStatusToString(BookingStatus s) {
  switch (s) {
    case BookingStatus.completed:
      return AppConstants.bookingCompleted;
    case BookingStatus.cancelled:
      return AppConstants.bookingCancelled;
    case BookingStatus.upcoming:
      return AppConstants.bookingUpcoming;
  }
}

class BookingModel {
  final String id;
  final String userId;
  final String courtId;
  final String venueId;
  final String venueName;
  final String courtName;
  final List<String> slotIds;
  final String date;
  final DateTime startTime;
  final DateTime endTime;
  final int durationMinutes;
  final double totalPrice;
  final double depositAmount;
  final double cashDueAmount;

  /// Malaaby's booking fee and the half of the court price collected online
  /// for the venue (see BookingPricing). Stored on new bookings; older
  /// bookings derive them from the amounts above.
  final double? _appFee;
  final double? _venueShare;

  /// Discount code used, and how much it took off the in-app payment
  /// (Malaaby pays for it; the venue still gets its full [venueShare]).
  final String? discountCode;
  final double discountAmount;
  final BookingStatus status;
  final bool isOpenMatch;
  final String? openMatchId;
  final String paymentMethod;
  final String paymentStatus;
  final String? paymentProofUrl;
  final DateTime createdAt;
  final DateTime? cancelledAt;

  const BookingModel({
    required this.id,
    required this.userId,
    required this.courtId,
    required this.venueId,
    required this.venueName,
    required this.courtName,
    required this.slotIds,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.durationMinutes,
    required this.totalPrice,
    this.depositAmount = 0.0,
    this.cashDueAmount = 0.0,
    double? appFee,
    double? venueShare,
    this.discountCode,
    this.discountAmount = 0.0,
    this.status = BookingStatus.upcoming,
    this.isOpenMatch = false,
    this.openMatchId,
    this.paymentMethod = 'card',
    this.paymentStatus = 'paid',
    this.paymentProofUrl,
    required this.createdAt,
    this.cancelledAt,
  })  : _appFee = appFee,
        _venueShare = venueShare;

  factory BookingModel.fromJson(Map<String, dynamic> json) => BookingModel(
        id: json['id'] as String? ?? '',
        userId: json['userId'] as String? ?? '',
        courtId: json['courtId'] as String? ?? '',
        venueId: json['venueId'] as String? ?? '',
        venueName: json['venueName'] as String? ?? '',
        courtName: json['courtName'] as String? ?? '',
        slotIds: List<String>.from(
          json['slotIds'] as List? ?? (json['slotId'] != null ? [json['slotId']] : []),
        ),
        date: json['date'] as String? ?? '',
        startTime: (json['startTime'] as Timestamp?)?.toDate() ?? DateTime.now(),
        endTime: (json['endTime'] as Timestamp?)?.toDate() ?? DateTime.now(),
        durationMinutes: json['durationMinutes'] as int? ?? 60,
        totalPrice: (json['totalPrice'] as num?)?.toDouble() ?? 0.0,
        depositAmount: (json['depositAmount'] as num?)?.toDouble() ?? 0.0,
        cashDueAmount: (json['cashDueAmount'] as num?)?.toDouble() ?? 0.0,
        appFee: (json['appFee'] as num?)?.toDouble(),
        venueShare: (json['venueShare'] as num?)?.toDouble(),
        discountCode: json['discountCode'] as String?,
        discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0.0,
        status: bookingStatusFromString(json['status'] as String? ?? AppConstants.bookingUpcoming),
        isOpenMatch: json['isOpenMatch'] as bool? ?? false,
        openMatchId: json['openMatchId'] as String?,
        paymentMethod: json['paymentMethod'] as String? ?? 'card',
        paymentStatus: json['paymentStatus'] as String? ?? 'paid',
        paymentProofUrl: json['paymentProofUrl'] as String?,
        createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        cancelledAt: json['cancelledAt'] != null
            ? (json['cancelledAt'] as Timestamp).toDate()
            : null,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'courtId': courtId,
        'venueId': venueId,
        'venueName': venueName,
        'courtName': courtName,
        'slotIds': slotIds,
        'date': date,
        'startTime': Timestamp.fromDate(startTime),
        'endTime': Timestamp.fromDate(endTime),
        'durationMinutes': durationMinutes,
        'totalPrice': totalPrice,
        'depositAmount': depositAmount,
        'cashDueAmount': cashDueAmount,
        'appFee': appFee,
        'venueShare': venueShare,
        if (discountCode != null) 'discountCode': discountCode,
        if (discountAmount > 0) 'discountAmount': discountAmount,
        'status': bookingStatusToString(status),
        'isOpenMatch': isOpenMatch,
        'openMatchId': openMatchId,
        'paymentMethod': paymentMethod,
        'paymentStatus': paymentStatus,
        'paymentProofUrl': paymentProofUrl,
        'createdAt': Timestamp.fromDate(createdAt),
        'cancelledAt': cancelledAt != null ? Timestamp.fromDate(cancelledAt!) : null,
      };

  /// Status as players should see it: a booking counts as completed as soon
  /// as its start time has passed, even before the server-side job
  /// (`completeStartedBookings`) has saved `completed`.
  BookingStatus effectiveStatus([DateTime? now]) {
    if (status != BookingStatus.upcoming) return status;
    return startTime.isAfter(now ?? DateTime.now()) ? BookingStatus.upcoming : BookingStatus.completed;
  }

  /// Half the court price, collected online, that Malaaby owes the venue.
  double get venueShare => _venueShare ?? (totalPrice - cashDueAmount);

  /// Malaaby's booking fee (what the app keeps).
  double get appFee => _appFee ?? (depositAmount + discountAmount - venueShare);

  /// What Malaaby actually keeps: its fee minus any discount it paid for.
  /// Can be negative when a code is bigger than the fee.
  double get malaabyEarning => appFee - discountAmount;

  BookingModel copyWith({
    BookingStatus? status,
    bool? isOpenMatch,
    String? openMatchId,
    String? paymentStatus,
    DateTime? cancelledAt,
  }) {
    return BookingModel(
      id: id,
      userId: userId,
      courtId: courtId,
      venueId: venueId,
      venueName: venueName,
      courtName: courtName,
      slotIds: slotIds,
      date: date,
      startTime: startTime,
      endTime: endTime,
      durationMinutes: durationMinutes,
      totalPrice: totalPrice,
      depositAmount: depositAmount,
      cashDueAmount: cashDueAmount,
      appFee: _appFee,
      venueShare: _venueShare,
      discountCode: discountCode,
      discountAmount: discountAmount,
      status: status ?? this.status,
      isOpenMatch: isOpenMatch ?? this.isOpenMatch,
      openMatchId: openMatchId ?? this.openMatchId,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentProofUrl: paymentProofUrl,
      createdAt: createdAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
    );
  }
}
