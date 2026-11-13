/// Status of an item in the offline synchronization queue
enum SyncItemStatus {
  pending,
  syncing,
  failed,

  /// The server rejected the transaction repeatedly; automatic replay has
  /// stopped and the record needs an operator to review and retry it.
  dead,
  completed,
}

/// Type of operational forecourt transaction
enum SyncActionType {
  closingReadings,
  remittanceSubmission,
  creditSale,
  fuelReturn,
  dailyCashAudit,
  branchExpense,
  tankDipAudit,
  fuelDelivery,
  priceChange,
  salaryAdjustment,
  bankDepositConfirmation,
  bankDepositRecord,
  interimCashDrop,
  posTransaction,
  evidencePhotoUpload,
  evidencePhotoDelete,
  evidencePhoto,
  remittanceVerification,
  shortageAdjustment,
  creditRepayment,
  tankStock,
  notification,
  shiftSession,
  tankCreate,
  nozzleCreate,
  creditCustomerCreate,
  shiftAdjustment,

  /// A staff member onboarded while the tablet was offline. The row is created
  /// on the server once connectivity returns.
  staffCreate,

  /// A queued record whose action type this build does not understand. It is
  /// never dispatched; it is parked for manual review instead of being
  /// replayed as an unrelated transaction.
  unknown,
}

/// Represents an idempotent forecourt transaction queued for database synchronization
class SyncQueueItem {
  final String id; // UUID / Idempotency Key
  final SyncActionType actionType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? ownerProfileId;
  final String? ownerAuthUserId;
  final String? ownerStationId;
  SyncItemStatus status;
  int retryCount;

  /// Consecutive server rejections. Unlike [retryCount] this never counts a
  /// transient network failure, so only a real refusal can dead-letter.
  int rejectionCount;
  String? lastError;
  DateTime? lastAttemptedAt;

  /// Earliest moment this item may be replayed again (exponential backoff).
  DateTime? nextAttemptAt;

  SyncQueueItem({
    required this.id,
    required this.actionType,
    required this.payload,
    required this.createdAt,
    this.ownerProfileId,
    this.ownerAuthUserId,
    this.ownerStationId,
    this.status = SyncItemStatus.pending,
    this.retryCount = 0,
    this.rejectionCount = 0,
    this.lastError,
    this.lastAttemptedAt,
    this.nextAttemptAt,
  });

  /// True when automatic replay has stopped for this record.
  bool get isDead => status == SyncItemStatus.dead;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'actionType': actionType.name,
      'payload': payload,
      'createdAt': createdAt.toIso8601String(),
      'ownerProfileId': ownerProfileId,
      'ownerAuthUserId': ownerAuthUserId,
      'ownerStationId': ownerStationId,
      'status': status.name,
      'retryCount': retryCount,
      'rejectionCount': rejectionCount,
      'lastError': lastError,
      'lastAttemptedAt': lastAttemptedAt?.toIso8601String(),
      'nextAttemptAt': nextAttemptAt?.toIso8601String(),
    };
  }

  factory SyncQueueItem.fromJson(Map<String, dynamic> json) {
    final rawActionType = json['actionType'] as String?;
    final resolvedActionType = SyncActionType.values.firstWhere(
      (e) => e.name == rawActionType,
      orElse: () => SyncActionType.unknown,
    );
    final isUnknownAction = resolvedActionType == SyncActionType.unknown;
    final storedStatus = SyncItemStatus.values.firstWhere(
      (e) => e.name == json['status'],
      orElse: () => SyncItemStatus.pending,
    );
    return SyncQueueItem(
      id: json['id'] as String,
      actionType: resolvedActionType,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
      createdAt: DateTime.parse(json['createdAt'] as String),
      ownerProfileId: json['ownerProfileId'] as String?,
      ownerAuthUserId: json['ownerAuthUserId'] as String?,
      ownerStationId: json['ownerStationId'] as String?,
      // An action this build cannot dispatch can never be replayed safely.
      status: isUnknownAction ? SyncItemStatus.dead : storedStatus,
      retryCount: json['retryCount'] as int? ?? 0,
      rejectionCount: json['rejectionCount'] as int? ?? 0,
      lastError: isUnknownAction
          ? 'Unsupported queued action type "${rawActionType ?? 'unknown'}". Review this record on a supported build.'
          : json['lastError'] as String?,
      lastAttemptedAt: json['lastAttemptedAt'] != null
          ? DateTime.parse(json['lastAttemptedAt'] as String)
          : null,
      nextAttemptAt: json['nextAttemptAt'] != null
          ? DateTime.parse(json['nextAttemptAt'] as String)
          : null,
    );
  }

  /// Legacy ownerless items are retained, never assigned to the next user.
  bool belongsTo(String? profileId, String? authUserId, String? stationId) =>
      profileId != null &&
      profileId.isNotEmpty &&
      authUserId != null &&
      authUserId.isNotEmpty &&
      stationId != null &&
      stationId.isNotEmpty &&
      ownerProfileId == profileId &&
      ownerAuthUserId == authUserId &&
      ownerStationId == stationId;

  String get humanTitle {
    switch (actionType) {
      case SyncActionType.evidencePhotoDelete:
        return 'Discard unused evidence photo';
      case SyncActionType.shiftAdjustment:
        return 'Pump expense / non-sale fuel';
      case SyncActionType.closingReadings:
        return 'Meter Closing Readings';
      case SyncActionType.remittanceSubmission:
        return 'Attendant Shift Remittance';
      case SyncActionType.creditSale:
        return 'Credit Account Dispense';
      case SyncActionType.fuelReturn:
        return 'Underground Tank Fuel Return';
      case SyncActionType.dailyCashAudit:
        return 'Cashier Daily Safe Audit';
      case SyncActionType.branchExpense:
        return 'Station Petty Cash Expense';
      case SyncActionType.tankDipAudit:
        return 'Underground Tank Dip Calibration';
      case SyncActionType.fuelDelivery:
        return 'Tanker Fuel Discharge Audit';
      case SyncActionType.priceChange:
        return 'Forecourt Retail Price Change';
      case SyncActionType.salaryAdjustment:
        return 'Monthly Payroll Settlement';
      case SyncActionType.remittanceVerification:
        return 'Cashier Remittance Verification';
      case SyncActionType.shortageAdjustment:
        return 'Salary Ledger Shortage Adjustment';
      case SyncActionType.creditRepayment:
        return 'Credit Customer Repayment';
      case SyncActionType.tankStock:
        return 'Tank Book Stock Update';
      case SyncActionType.notification:
        return 'Operational Notification';
      case SyncActionType.shiftSession:
        return 'Attendant Shift Session';
      case SyncActionType.tankCreate:
        return 'Station Tank Setup';
      case SyncActionType.nozzleCreate:
        return 'Station Nozzle Setup';
      case SyncActionType.creditCustomerCreate:
        return 'Credit Customer Onboard';
      case SyncActionType.staffCreate:
        return 'Staff Onboarding';
      case SyncActionType.bankDepositConfirmation:
        return 'Commercial Bank Deposit Verification';
      case SyncActionType.bankDepositRecord:
        return 'Bank Deposit Cash Handover';
      case SyncActionType.interimCashDrop:
        return 'Interim Cash Drop to Cashier';
      case SyncActionType.posTransaction:
        return 'POS / Bank Transfer Sale';
      case SyncActionType.evidencePhotoUpload:
        return 'Forecourt Receipt / Waybill Photo';
      case SyncActionType.evidencePhoto:
        return 'POS Transaction Evidence Photo';
      case SyncActionType.unknown:
        return 'Unsupported Queued Record';
    }
  }
}
