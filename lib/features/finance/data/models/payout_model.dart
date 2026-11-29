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

  static const methods = ['Vodafone Cash', 'InstaPay', 'Bank transfer', 'Cash'];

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
