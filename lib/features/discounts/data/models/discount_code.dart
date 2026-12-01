import 'package:cloud_firestore/cloud_firestore.dart';

/// A discount code created by a Malaaby admin.
///
/// The discount comes off what the player pays in the app; Malaaby pays for
/// it out of its fee, so the venue still gets its full half of the court price.
/// Stored in `discountCodes/{CODE}` (the document id is the code in capitals).
class DiscountCode {
  static const percent = 'percent';
  static const fixed = 'fixed';

  final String code;

  /// [percent] (e.g. 20 → 20% off) or [fixed] (e.g. 50 → EGP 50 off).
  final String type;
  final double value;

  /// How many bookings may use it; null = no limit.
  final int? maxUses;
  final int usedCount;

  /// Last moment it works; null = never expires.
  final DateTime? expiresAt;

  /// Venues it works at; empty = every venue.
  final List<String> venueIds;

  final bool active;
  final DateTime createdAt;

  const DiscountCode({
    required this.code,
    required this.type,
    required this.value,
    this.maxUses,
    this.usedCount = 0,
    this.expiresAt,
    this.venueIds = const [],
    this.active = true,
    required this.createdAt,
  });

  /// "SUMMER20" — trimmed, capitals, no spaces.
  static String normalize(String input) => input.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

  bool get isPercent => type == percent;
  bool get isUsedUp => maxUses != null && usedCount >= maxUses!;
  bool isExpired(DateTime now) => expiresAt != null && !now.isBefore(expiresAt!);

  /// "20% off" / "EGP 50 off".
  String get label => isPercent ? '${_num(value)}% off' : 'EGP ${_num(value)} off';

  /// Why the code can't be used for a booking at [venueId], or null if it can.
  String? problemFor(String venueId, DateTime now) {
    if (!active) return 'This code is no longer active.';
    if (isExpired(now)) return 'This code has expired.';
    if (isUsedUp) return 'This code has been fully used.';
    if (venueIds.isNotEmpty && !venueIds.contains(venueId)) return "This code doesn't work at this venue.";
    return null;
  }

  /// Discount on [amount] (what the player pays in the app), never more than it.
  double discountOn(double amount) {
    if (amount <= 0 || value <= 0) return 0;
    final raw = isPercent ? amount * value / 100 : value;
    final d = raw > amount ? amount : raw;
    return (d * 100).roundToDouble() / 100;
  }

  factory DiscountCode.fromJson(Map<String, dynamic> json) => DiscountCode(
        code: json['code'] as String? ?? '',
        type: json['type'] == fixed ? fixed : percent,
        value: (json['value'] as num?)?.toDouble() ?? 0,
        maxUses: (json['maxUses'] as num?)?.toInt(),
        usedCount: (json['usedCount'] as num?)?.toInt() ?? 0,
        expiresAt: (json['expiresAt'] as Timestamp?)?.toDate(),
        venueIds: List<String>.from(json['venueIds'] as List? ?? const []),
        active: json['active'] as bool? ?? true,
        createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'type': type,
        'value': value,
        'maxUses': maxUses,
        'usedCount': usedCount,
        'expiresAt': expiresAt == null ? null : Timestamp.fromDate(expiresAt!),
        'venueIds': venueIds,
        'active': active,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}
