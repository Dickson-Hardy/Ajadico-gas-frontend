class InterimCashDrop {
  final String id;
  final String? shiftId;
  final String stationId;
  final String attendantId;
  final String attendantName;
  final double amount;
  final double? originalAmount;
  final double? countedAmount;
  final String? reviewNote, correctionNote;
  final bool needsCorrection;
  final int revision;
  final List<String> pumpNames;
  final List<Map<String, dynamic>> reviewHistory;
  String status; // 'pending', 'acknowledged'
  String? acknowledgedBy;
  DateTime? acknowledgedAt;
  final String? notes;
  final DateTime createdAt;

  InterimCashDrop({
    required this.id,
    this.shiftId,
    required this.stationId,
    required this.attendantId,
    required this.attendantName,
    required this.amount,
    this.originalAmount,
    this.countedAmount,
    this.reviewNote,
    this.correctionNote,
    this.needsCorrection = false,
    this.revision = 0,
    this.pumpNames = const [],
    this.reviewHistory = const [],
    this.status = 'pending',
    this.acknowledgedBy,
    this.acknowledgedAt,
    this.notes,
    required this.createdAt,
  });

  bool get isAcknowledged => status == 'acknowledged';

  factory InterimCashDrop.fromJson(Map<String, dynamic> json) {
    final attendantProfile = json['profiles'] as Map?;
    final attendantName = json['attendant_name'] ??
        attendantProfile?['full_name'] ??
        attendantProfile?['display_name'] ??
        'Name unavailable';

    return InterimCashDrop(
      id: json['id'] as String,
      shiftId: json['shift_id'] as String?,
      stationId: json['station_id'] as String? ?? '',
      attendantId: json['attendant_id'] as String? ?? '',
      attendantName: attendantName,
      amount: (json['amount'] as num).toDouble(),
      originalAmount: (json['original_amount'] as num?)?.toDouble(),
      countedAmount: (json['counted_amount'] as num?)?.toDouble(),
      reviewNote: json['review_note'] as String?,
      correctionNote: json['correction_note'] as String?,
      needsCorrection: json['needs_correction'] == true,
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      pumpNames:
          (json['pump_names'] as List? ?? []).map((p) => p.toString()).toList(),
      reviewHistory: (json['review_history'] as List? ?? [])
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList(),
      status: json['status'] as String? ?? 'pending',
      acknowledgedBy: json['acknowledged_by'] as String?,
      acknowledgedAt: json['acknowledged_at'] != null
          ? DateTime.tryParse(json['acknowledged_at'])
          : null,
      notes: json['notes'] as String?,
      createdAt: DateTime.tryParse(json['created_at'] ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'shift_id': shiftId,
      'station_id': stationId,
      'attendant_id': attendantId,
      'amount': amount,
      'status': status,
      'acknowledged_by': acknowledgedBy,
      'acknowledged_at': acknowledgedAt?.toIso8601String(),
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
