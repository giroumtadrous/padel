import 'package:cloud_firestore/cloud_firestore.dart';

/// Money Malaaby sent to a venue owner (recorded by an app admin).
class PayoutModel {
  final String id;
  final String venueId;
  final String venueName;
  final double amount;
  final String method;
  final String note;
  final DateTime createdAt;
  final String createdBy;

  const PayoutModel({
    required this.id,
    required this.venueId,
    required this.venueName,
    required this.amount,
    required this.method,
    this.note = '',
    required this.createdAt,
    this.createdBy = '',
  });

  static const methods = ['InstaPay', 'Mobile wallet', 'Bank transfer', 'Cash'];

  factory PayoutModel.fromJson(Map<String, dynamic> json) => PayoutModel(
        id: json['id'] as String? ?? '',
        venueId: json['venueId'] as String? ?? '',
        venueName: json['venueName'] as String? ?? '',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        method: json['method'] as String? ?? '',
        note: json['note'] as String? ?? '',
        createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        createdBy: json['createdBy'] as String? ?? '',
      );
}

/// How Malaaby pays a venue (set by Malaaby admins, readable by the owner).
/// Kept in `venuePayoutInfo/{venueId}`, not on the public venue document.
class PayoutInfo {
  final String method; // one of PayoutModel.methods
  final String phone;
  final String phone2;
  final String accountName;
  final String note;

  const PayoutInfo({
    required this.method,
    this.phone = '',
    this.phone2 = '',
    this.accountName = '',
    this.note = '',
  });

  bool get isEmpty => phone.trim().isEmpty && accountName.trim().isEmpty && note.trim().isEmpty;

  /// "InstaPay · 01012345678" for lists.
  String get summary => [method, if (phone.isNotEmpty) phone].join(' · ');

  factory PayoutInfo.fromJson(Map<String, dynamic> json) => PayoutInfo(
        method: json['method'] as String? ?? PayoutModel.methods.first,
        phone: json['phone'] as String? ?? '',
        phone2: json['phone2'] as String? ?? '',
        accountName: json['accountName'] as String? ?? '',
        note: json['note'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'method': method,
        'phone': phone.trim(),
        'phone2': phone2.trim(),
        'accountName': accountName.trim(),
        'note': note.trim(),
      };
}

/// A venue owner asking Malaaby to send what it owes them.
class PayoutRequest {
  static const pending = 'pending';
  static const paid = 'paid';

  final String id;
  final String venueId;
  final String venueName;
  final String requestedBy;
  final String requestedByName;
  final double amount;
  final String status;
  final String note;
  final DateTime createdAt;

  const PayoutRequest({
    required this.id,
    required this.venueId,
    required this.venueName,
    required this.requestedBy,
    this.requestedByName = '',
    required this.amount,
    required this.status,
    this.note = '',
    required this.createdAt,
  });

  bool get isPending => status == pending;

  factory PayoutRequest.fromJson(Map<String, dynamic> json) => PayoutRequest(
        id: json['id'] as String? ?? '',
        venueId: json['venueId'] as String? ?? '',
        venueName: json['venueName'] as String? ?? '',
        requestedBy: json['requestedBy'] as String? ?? '',
        requestedByName: json['requestedByName'] as String? ?? '',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        status: json['status'] as String? ?? pending,
        note: json['note'] as String? ?? '',
        createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
}
