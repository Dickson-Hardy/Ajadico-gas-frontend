import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:intl/intl.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/operations_policy.dart';
import '../models/shift_adjustment.dart';
import '../core/storage/evidence_reference.dart';
import 'package:flutter/material.dart';
import '../core/network/supabase_repository.dart';
import '../core/notifications/forecourt_notification.dart';
import '../core/notifications/notification_service.dart';
import '../core/offline/offline_sync_service.dart';
import '../core/offline/sync_queue_item.dart';
import '../core/utils/currency_formatter.dart';
import '../core/utils/business_day.dart';
import '../models/bank_deposit.dart';
import '../models/credit_customer.dart';
import '../models/interim_cash_drop.dart';
import '../models/monthly_payroll_settlement.dart';
import '../models/nozzle.dart';
import '../models/pos_transaction.dart';
import '../models/station.dart';
import '../models/user_profile.dart';

/// Models for real-time forecourt operations
class ShiftSubmission {
  final double approvedPumpExpenses;
  final double approvedNonSaleFuel;
  final String id;
  final String shiftId;
  final String attendantName;
  final String attendantId;
  final String shiftType; // 'Morning' or 'Evening'
  final DateTime submittedAt;
  final List<NozzleItem> nozzles;
  final double expectedSalesValue;
  final double cashDeclared;
  final double posCardDeclared;
  final double posTransferDeclared;
  final double bankTransferDeclared;
  final double creditSalesDeclared;
  final List<String> evidencePhotos;
  final List<InterimCashDrop> cashDrops;
  final List<PosTransaction> posTransactions;
  final double finalCashHandover;
  String status; // 'Pending Verification', 'Verified', 'Flagged Unresolved'
  String? cashierComment;
  DateTime? verifiedAt;

  ShiftSubmission({
    this.approvedPumpExpenses = 0,
    this.approvedNonSaleFuel = 0,
    required String id,
    String? shiftId,
    required this.attendantName,
    required this.attendantId,
    required this.shiftType,
    required this.submittedAt,
    required this.nozzles,
    required this.expectedSalesValue,
    required this.cashDeclared,
    required this.posCardDeclared,
    required this.posTransferDeclared,
    required this.bankTransferDeclared,
    required this.creditSalesDeclared,
    required this.evidencePhotos,
    this.cashDrops = const [],
    this.posTransactions = const [],
    this.finalCashHandover = 0.0,
    this.status = 'Pending Verification',
    this.cashierComment,
    this.verifiedAt,
  })  : id = id,
        shiftId = shiftId ?? id;

  double get totalMoneyDeclared =>
      cashDeclared +
      posCardDeclared +
      posTransferDeclared +
      bankTransferDeclared;

  double get variance =>
      (totalMoneyDeclared + creditSalesDeclared + approvedPumpExpenses) -
      expectedSalesValue;

  bool get isBalanced => variance.abs() < 1.0;
  bool get isShortage => variance < -1.0;
}

class LiveTankStock {
  final String code;
  final String product;
  final double capacity;
  double bookStock;
  double physicalDip;
  DateTime lastDipTime;
  DateTime? lastDailyDipAt;
  bool isInterlocked;
  String? supplyGroup;
  String get connectionName => supplyGroup ?? 'Default connection';
  bool isActiveSupply;

  LiveTankStock({
    required this.code,
    required this.product,
    required this.capacity,
    required this.bookStock,
    required this.physicalDip,
    required this.lastDipTime,
    this.lastDailyDipAt,
    this.isInterlocked = false,
    this.supplyGroup,
    this.isActiveSupply = true,
  });

  double get variance => physicalDip - bookStock;
  double get variancePercent =>
      (bookStock > 0) ? (variance / bookStock) * 100 : 0.0;
  bool get hasDeficit => variance < -50.0;
  bool get isLowStock => physicalDip < (capacity * 0.20);
}

class BranchExpense {
  final String id;
  final String category;
  final double amount;
  final String paymentSource; // 'Cash Drawer' or 'Direct Bank Transfer'
  final String description;
  final String recordedBy;
  final String recordedByRole; // 'cashier', 'manager', 'director'
  String status; // 'Approved', 'Pending Approval', 'Rejected'
  String? approvedBy;
  DateTime? approvedAt;
  final String? receiptUrl;
  final DateTime recordedAt;

  BranchExpense({
    required this.id,
    required this.category,
    required this.amount,
    required this.paymentSource,
    required this.description,
    required this.recordedBy,
    this.recordedByRole = 'manager',
    this.status = 'Approved',
    this.approvedBy,
    this.approvedAt,
    this.receiptUrl,
    required this.recordedAt,
  });

  bool get isApproved => status == 'Approved';
  bool get isPending => status == 'Pending Approval';
  bool get isRejected => status == 'Rejected';
}

class FuelDeliveryRecord {
  final String id;
  final String tankCode;
  final String supplier;
  final String waybillNumber;
  final double statedLitres;
  final double dipBefore;
  final double dipAfter;
  final double receivedLitres;
  final double discrepancy;
  final double purchasePricePerLitre;
  final DateTime deliveredAt;
  final List<String> waybillReferences;

  FuelDeliveryRecord({
    required this.id,
    required this.tankCode,
    required this.supplier,
    required this.waybillNumber,
    required this.statedLitres,
    required this.dipBefore,
    required this.dipAfter,
    required this.receivedLitres,
    required this.discrepancy,
    required this.purchasePricePerLitre,
    required this.deliveredAt,
    this.waybillReferences = const [],
  });
}

class SalaryAdjustment {
  final String id;
  final String? attendantId;
  final String? stationId;
  final String attendantName;
  final String station;
  final String shiftRef;
  final double amount; // negative for shortage
  String
      status; // 'Pending Review', 'Salary Deduction Approved', 'Waived by Director'
  final DateTime recordedAt;

  SalaryAdjustment({
    required this.id,
    this.attendantId,
    this.stationId,
    required this.attendantName,
    required this.station,
    required this.shiftRef,
    required this.amount,
    this.status = 'Pending Review',
    required this.recordedAt,
  });
}

class ShiftCreditSaleRecord {
  final String id;
  final String? shiftId;
  final String attendantId;
  final String customerId;
  final String customerName;
  final int nozzleNumber;
  final String? pumpId, pumpName;
  final double litres;
  final double amount;
  final String vehiclePlate;
  final String driverName;
  final DateTime recordedAt;

  ShiftCreditSaleRecord({
    required this.id,
    this.shiftId,
    required this.attendantId,
    required this.customerId,
    required this.customerName,
    required this.nozzleNumber,
    this.pumpId,
    this.pumpName,
    required this.litres,
    required this.amount,
    required this.vehiclePlate,
    required this.driverName,
    required this.recordedAt,
  });
}

/// Central Reactive State Store for the entire Filling Station System
/// Integrates with OfflineSyncService (Phase 2), Camera (Phase 3), and Kiosk (Phase 4)
class StationAppState extends ChangeNotifier {
  static final StationAppState instance = StationAppState._internal();
  StationAppState._internal() {
    _initDefaultState();
    _wireNotificationPersistence();
  }

  final _syncService = OfflineSyncService.instance;
  final _notifService = NotificationService.instance;
  SharedPreferences? _workspacePrefs;
  Future<void> _workspaceWrite = Future<void>.value();
  String? _shiftOpenedAt;
  final Set<String> _appliedPriceIds = {};

  Future<void> initializeLocalPersistence() async {
    _workspacePrefs = await SharedPreferences.getInstance();
  }

  String get _workspaceKey =>
      'shift_workspace_$_currentStationId/${_currentUser.id}';

  void _saveShiftWorkspace() {
    final prefs = _workspacePrefs;
    if (prefs == null ||
        _currentUser.role != UserRole.attendant ||
        _currentShiftId == null) return;
    final key = _workspaceKey;
    final data = jsonEncode({
      'shiftId': _currentShiftId,
      'shiftType': _sessionShiftType,
      'openedAt': _shiftOpenedAt,
      'rowCreated': _shiftSessionRowCreated,
      'appliedPriceIds': _appliedPriceIds.toList(),
      'closingSubmitted': _closingReadingsSubmitted,
      'remittanceSubmitted': _remittanceSubmitted,
      'nozzles': _nozzles.map((n) => n.toJson()).toList(),
    });
    _workspaceWrite = _workspaceWrite.catchError((Object _) {}).then((_) async {
      if (!await prefs.setString(key, data))
        throw StateError('Could not save shift progress.');
    });
    unawaited(_workspaceWrite.catchError((Object e) {
      debugPrint('$e');
    }));
  }

  Future<void> flushShiftWorkspace() async {
    _saveShiftWorkspace();
    await _workspaceWrite;
  }

  void _restoreShiftWorkspace() {
    final raw = _workspacePrefs?.getString(_workspaceKey);
    if (raw == null) return;
    final row = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final opened = DateTime.tryParse(row['openedAt'] as String? ?? '');
    final now = DateTime.now();
    if (row['remittanceSubmitted'] == true &&
        opened != null &&
        (opened.year != now.year ||
            opened.month != now.month ||
            opened.day != now.day)) return;
    _currentShiftId = row['shiftId'] as String;
    _sessionShiftType = row['shiftType'] as String?;
    _shiftOpenedAt = row['openedAt'] as String?;
    _shiftSessionRowCreated = row['rowCreated'] == true;
    _closingReadingsSubmitted = row['closingSubmitted'] == true;
    _remittanceSubmitted = row['remittanceSubmitted'] == true;
    _appliedPriceIds
      ..clear()
      ..addAll((row['appliedPriceIds'] as List? ?? []).cast<String>());
    _nozzles = (row['nozzles'] as List)
        .map((r) => NozzleItem.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<void> prepareAuthenticatedShift(UserProfile user) async {
    if (user.role != UserRole.attendant) return;
    if (_workspacePrefs == null) await initializeLocalPersistence();
    await _workspaceWrite;
    final key = 'shift_workspace_${user.stationId}/${user.id}';
    final raw = _workspacePrefs!.getString(key);
    final cached = raw == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final repo = SupabaseRepository.instance;
    final authId = repo.authUserId;
    final result = await repo.openOrResumeShift(
        user.stationId!, cached['shiftId'] as String? ?? repo.generateUuid());
    if (repo.authUserId != authId)
      throw StateError('Your sign-in session changed.');
    _waitingShiftProfileId = user.id;
    _waitingShiftMessage = switch (result['waiting_reason']) {
      'previous_handover' =>
        'Your pumps are assigned. Wait for the previous attendant to submit closing readings and handover, then check again.',
      'pump_or_price_setup' =>
        'Your pumps are assigned. Ask your manager to check the pump status and selling prices, then check again.',
      _ => null,
    };
    if (result['shift'] == null) {
      if (!await _workspacePrefs!.remove(key))
        throw StateError('Could not clear the old shift session.');
      return;
    }
    final row = Map<String, dynamic>.from(result['shift'] as Map);
    if (row['opened_by'] != user.id)
      throw StateError('This shift does not belong to your account.');
    final same = cached['shiftId'] == row['id'];
    final workspace = {
      'shiftId': row['id'],
      'shiftType': row['shift_type'] == 'morning' ? 'Morning' : 'Evening',
      'openedAt': row['opened_at'],
      'rowCreated': true,
      'closingSubmitted': same
          ? cached['closingSubmitted'] == true
          : (result['pumps'] as List).isNotEmpty &&
              (result['pumps'] as List)
                  .every((n) => (n as Map)['closingReading'] != null),
      'remittanceSubmitted': (same && cached['remittanceSubmitted'] == true) ||
          row['status'] != 'open',
      'appliedPriceIds': same ? cached['appliedPriceIds'] ?? [] : [],
      'nozzles': (result['pumps'] as List).map((pump) {
        if (!same) return pump;
        return (cached['nozzles'] as List? ?? [])
                .where((saved) =>
                    saved is Map && saved['id'] == (pump as Map)['id'])
                .firstOrNull ??
            pump;
      }).toList(),
    };
    if (!await _workspacePrefs!.setString(key, jsonEncode(workspace)))
      throw StateError('Could not save shift session.');
  }

  @override
  void notifyListeners() {
    _saveShiftWorkspace();
    super.notifyListeners();
  }

  /// Central role gate for every money-moving mutator.
  /// A blocked action must never reach the local ledger, the outbox or the server.
  bool _roleAllows(Set<UserRole> roles) =>
      currentUser.isActive && roles.contains(currentUser.role);

  void _requireRole(Set<UserRole> roles, String action) {
    if (currentUser.isActive &&
        currentUser.role == UserRole.attendant &&
        roles.contains(UserRole.attendant) &&
        !hasAssignedShift) {
      throw StateError(
          'Ask your manager to assign pumps for this shift before recording sales.');
    }
    if (!_roleAllows(roles)) {
      throw StateError(
          '$action is restricted to ${roles.map((r) => r.name).join(', ')}.');
    }
  }

  void _requireCashier(String action) {
    if (!currentUser.canActAsCashier) {
      throw StateError(
          '$action is restricted to cashier accounts and managers with cashier access. Ask the director to enable it.');
    }
  }

  Future<bool> setManagerCashierEnabled(String profileId, bool enabled) async {
    if (!_roleAllows({UserRole.director})) return false;
    final owner = _syncService.captureOwner;
    if (!await SupabaseRepository.instance
            .setManagerCashierEnabled(profileId, enabled) ||
        !_syncService.isCurrentOwner(owner)) return false;
    final index = _staff
        .indexWhere((p) => p.id == profileId && p.role == UserRole.manager);
    if (index >= 0) _staff[index] = _staff[index].withCashierEnabled(enabled);
    notifyListeners();
    return true;
  }

  bool _refreshingResponsibilities = false;
  Future<void> refreshManagerResponsibilities() async {
    if (_refreshingResponsibilities ||
        currentUser.role != UserRole.manager ||
        !currentUser.isActive) return;
    final owner = _syncService.captureOwner;
    _refreshingResponsibilities = true;
    try {
      final repo = SupabaseRepository.instance;
      final enabled = await repo.fetchOwnCashierAccess();
      if (!_syncService.isCurrentOwner(owner)) return;
      if (enabled != null)
        _currentUser = _currentUser.withCashierEnabled(enabled);
      final rows = await repo.fetchLiveTanks(currentStationCode);
      if (!_syncService.isCurrentOwner(owner)) return;
      for (final tank in _tanks) {
        final row = rows.where((r) => r['code'] == tank.code).firstOrNull;
        if (row == null) continue;
        tank.lastDailyDipAt =
            DateTime.tryParse(row['last_daily_dip_at']?.toString() ?? '');
      }
      notifyListeners();
    } finally {
      _refreshingResponsibilities = false;
    }
  }

  /// Only a manager's measured daily audit completes the morning check.
  bool dailyDipConfirmed(LiveTankStock tank, DateTime now) =>
      tank.lastDailyDipAt != null &&
      BusinessDay.key(tank.lastDailyDipAt!) == BusinessDay.key(now);

  bool dailyDipQueued(LiveTankStock tank, DateTime now) =>
      _syncService.queue.any((item) =>
          item.actionType == SyncActionType.tankDipAudit &&
          item.ownerProfileId == currentUser.id &&
          item.ownerStationId == currentStationId &&
          item.status != SyncItemStatus.dead &&
          item.status != SyncItemStatus.completed &&
          item.payload['tank_code'] == tank.code &&
          BusinessDay.key(DateTime.tryParse(
                      item.payload['recorded_at']?.toString() ?? '') ??
                  DateTime.fromMillisecondsSinceEpoch(0)) ==
              BusinessDay.key(now));

  OperationsPolicy? _operationsPolicy;
  OperationsPolicy? get operationsPolicy => _operationsPolicy;
  Future<bool> configureOperationsPolicy(
      {required double cashierLimit,
      required double managerLimit,
      required List<String> categories,
      required int expectedRevision}) async {
    if (!currentUser.isActive || currentUser.role != UserRole.director)
      return false;
    try {
      OperationsPolicy(
          revision: expectedRevision + 1,
          cashierApprovalLimit: cashierLimit,
          managerApprovalLimit: managerLimit,
          expenseCategories: categories);
    } on FormatException {
      return false;
    }
    final owner = _syncService.captureOwner;
    final saved = await SupabaseRepository.instance.configureOperationsPolicy(
        cashierLimit: cashierLimit,
        managerLimit: managerLimit,
        categories: categories,
        expectedRevision: expectedRevision);
    if (saved == null || !_syncService.isCurrentOwner(owner)) return false;
    applyOperationsPolicy(saved);
    return true;
  }

  final Map<String, ShiftAdjustment> _shiftAdjustments = {};
  List<ShiftAdjustment> get shiftAdjustments {
    // Pending records are recoverable from the owner-partitioned durable outbox.
    final merged = Map<String, ShiftAdjustment>.from(_shiftAdjustments);
    for (final item in _syncService.queue) {
      if (item.actionType != SyncActionType.shiftAdjustment) continue;
      final row = ShiftAdjustment.fromJson(item.payload);
      if (row.stationCode == currentStationCode)
        merged.putIfAbsent(row.id, () => row);
    }
    return merged.values
        .where((e) => e.stationCode == currentStationCode)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  List<ShiftAdjustment> adjustmentsForShift(
          String shiftId, String attendantId) =>
      shiftAdjustments
          .where((e) => e.shiftId == shiftId && e.attendantId == attendantId)
          .toList();
  ShiftAdjustmentTotals get currentShiftAdjustments => ShiftAdjustmentTotals(
      adjustmentsForShift(currentShiftId, currentUser.id));

  ShiftAdjustment recordShiftAdjustment(
      {required ShiftAdjustmentKind kind,
      required String reason,
      required List<String> evidence,
      String category = '',
      double amount = 0,
      double litres = 0,
      int? nozzleNumber}) {
    if (!hasAssignedShift ||
        !currentUser.isActive ||
        currentUser.role != UserRole.attendant ||
        currentStationCode.isEmpty ||
        remittanceSubmitted ||
        reason.trim().isEmpty ||
        reason.trim().length > 2000 ||
        evidence.isEmpty ||
        evidence.length > 4 ||
        evidence.any((e) => EvidenceReference.parse(e) == null)) {
      throw StateError(
          'An active attendant shift, reason and evidence are required.');
    }
    String? tankCode;
    double price = 0;
    if (kind == ShiftAdjustmentKind.expense) {
      amount = double.parse(amount.toStringAsFixed(2));
      if (operationsPolicy == null ||
          !operationsPolicy!.expenseCategories.contains(category) ||
          !amount.isFinite ||
          amount <= 0 ||
          amount >= 1000000000000)
        throw ArgumentError('Choose a configured category and valid amount.');
    } else {
      final nozzle =
          nozzles.where((n) => n.nozzleNumber == nozzleNumber).firstOrNull;
      if (nozzle == null ||
          !litres.isFinite ||
          litres <= 0 ||
          !nozzle.pricePerLitre.isFinite ||
          nozzle.pricePerLitre <= 0 ||
          (kind == ShiftAdjustmentKind.generatorFuel &&
              nozzle.productName != 'AGO')) {
        throw ArgumentError(
            'Choose a valid pump and volume; generator fuel must use AGO.');
      }
      tankCode = nozzle.tankCode;
      litres = double.parse(litres.toStringAsFixed(3));
      price = double.parse(nozzle.pricePerLitre.toStringAsFixed(2));
      amount = double.parse((litres * price).toStringAsFixed(2));
      if (!amount.isFinite ||
          amount <= 0 ||
          amount >= 1000000000000 ||
          litres <= 0 ||
          litres >= 100000000000)
        throw ArgumentError('Volume/value is out of range.');
    }
    final entry = ShiftAdjustment(
        id: SupabaseRepository.instance.generateUuid(),
        shiftId: currentShiftId,
        stationCode: currentStationCode,
        attendantId: currentUser.id,
        attendantName: currentUser.displayName,
        kind: kind,
        reason: reason.trim(),
        category: category,
        amount: double.parse(amount.toStringAsFixed(2)),
        litres: kind == ShiftAdjustmentKind.expense ? 0 : litres,
        pricePerLitre: price,
        nozzleNumber: nozzleNumber,
        pumpId: nozzles
            .where((n) => n.nozzleNumber == nozzleNumber)
            .firstOrNull
            ?.id,
        pumpName: nozzles
            .where((n) => n.nozzleNumber == nozzleNumber)
            .firstOrNull
            ?.label,
        tankCode: tankCode,
        evidence: List.unmodifiable(evidence),
        createdAt: DateTime.now());
    _shiftAdjustments[entry.id] = entry;
    _syncService.enqueue(
        actionType: SyncActionType.shiftAdjustment, payload: entry.toJson());
    notifyListeners();
    return entry;
  }

  Future<bool> reviewShiftAdjustment(
      String id, bool approved, String notes) async {
    final entry = shiftAdjustments.where((e) => e.id == id).firstOrNull;
    final policy = operationsPolicy;
    if (!currentUser.isActive ||
        entry == null ||
        !entry.isPending ||
        entry.attendantId == currentUser.id ||
        policy == null ||
        ![UserRole.cashier, UserRole.manager, UserRole.director]
            .contains(currentUser.role) ||
        (currentUser.role == UserRole.cashier &&
            entry.amount > policy.cashierApprovalLimit) ||
        (currentUser.role == UserRole.manager &&
            entry.amount > policy.managerApprovalLimit) ||
        notes.trim().isEmpty) return false;
    final owner = _syncService.captureOwner;
    final entryTankCode = entry.tankCode;
    final stockBefore = (entryTankCode == null || entryTankCode.isEmpty)
        ? null
        : tanks.where((t) => t.code == entryTankCode).firstOrNull?.bookStock;
    final result = await SupabaseRepository.instance
        .reviewShiftAdjustment(id, approved, notes.trim());
    if (result == null || !_syncService.isCurrentOwner(owner)) return false;
    _shiftAdjustments[id] = result;
    if (result.isApproved &&
        result.kind == ShiftAdjustmentKind.calibrationReturn) {
      // The review RPC restores the book stock atomically on the server. The
      // local figure only mirrors that restore, and only while it has not been
      // refreshed from the server in the meantime — otherwise the same litres
      // would be added twice.
      final resultTankCode = result.tankCode;
      final tank = (resultTankCode == null || resultTankCode.isEmpty)
          ? null
          : tanks.where((t) => t.code == resultTankCode).firstOrNull;
      if (tank != null && tank.bookStock == stockBefore) {
        tank.bookStock += result.litres;
      }
    }
    // Stock restoration for calibration is applied atomically by the review RPC.
    // Physical dip remains an actual measurement, never an estimated adjustment.
    notifyListeners();
    return true;
  }

  void applyOperationsPolicy(OperationsPolicy policy) {
    _operationsPolicy = policy;
    notifyListeners();
  }

  Future<void> refreshAuthenticatedPolicy() async {
    final repo = SupabaseRepository.instance;
    final authId = repo.authUserId;
    final profileId = currentUser.id;
    if (authId == null || !currentUser.isActive) return;
    final policy = await repo.fetchOperationsPolicy();
    if (repo.authUserId == authId && currentUser.id == profileId) {
      _operationsPolicy = policy;
      notifyListeners();
    }
  }

  // 1. Current Session
  UserProfile _currentUser = UserProfile.signedOut;
  UserProfile get currentUser => _currentUser;

  void setCurrentUser(UserProfile user) {
    _saveShiftWorkspace();
    if (_currentUser.id != user.id) {
      _currentShiftId = null;
      _shiftSessionRowCreated = false;
      _sessionShiftType = null;
      resetShiftProgress();
    }
    _currentUser = user;
    _syncService.bindOwner(
        profileId: user.id,
        authUserId: SupabaseRepository.instance.authUserId,
        stationId: _currentStationId);
    if (user.role == UserRole.attendant) {
      _restoreShiftWorkspace();
      if (_currentShiftId == null) _nozzles.clear();
    }
    notifyListeners();
  }

  void clearSession() {
    _saveShiftWorkspace();
    _syncService.bindOwner();
    _currentUser = UserProfile.signedOut;
    _otherCashOutflows = 0;
    _otherCashOutflowsDay = null;
    _otherCashOutflowsLoaded = false;
    _currentShiftId = null;
    _shiftSessionRowCreated = false;
    _sessionShiftType = null;
    resetShiftProgress();
    // A signed out tablet must not keep acting for a branch.
    SupabaseRepository.instance.setRequestStation(code: '', id: '');
    notifyListeners();
  }

  // 1d. Shift Session (one shared id per attendant session — closing
  // readings, remittance, drops and POS all reference it)
  String? _currentShiftId;
  bool _shiftSessionRowCreated = false;

  /// The shift type of the session that was opened. It is captured once so a
  /// shift that is handed over after the 14:00 boundary is still reported as
  /// the shift it actually was (the database stores one row per shift type).
  String? _sessionShiftType;

  String get currentShiftId {
    if (_currentShiftId == null &&
        currentUser.role == UserRole.attendant &&
        SupabaseRepository.instance.isConnected) return '';
    return _currentShiftId ??= SupabaseRepository.instance.generateUuid();
  }

  String _shiftTypeNow() => DateTime.now().hour < 14 ? 'Morning' : 'Evening';

  String? _waitingShiftProfileId, _waitingShiftMessage;
  String? get shiftStartMessage =>
      _waitingShiftProfileId == currentUser.id ? _waitingShiftMessage : null;

  bool get hasAssignedShift =>
      _currentShiftId != null && _nozzles.isNotEmpty && !_remittanceSubmitted;
  Future<bool> checkAssignedShift() async {
    if (currentUser.role != UserRole.attendant ||
        !currentUser.isActive ||
        !SupabaseRepository.instance.isConnected) return false;
    final owner = _syncService.captureOwner;
    final user = currentUser;
    await prepareAuthenticatedShift(user);
    if (!_syncService.isCurrentOwner(owner)) return false;
    _currentShiftId = null;
    _shiftSessionRowCreated = false;
    _sessionShiftType = null;
    _shiftOpenedAt = null;
    _closingReadingsSubmitted = false;
    _remittanceSubmitted = false;
    _appliedPriceIds.clear();
    _nozzles.clear();
    _restoreShiftWorkspace();
    notifyListeners();
    return hasAssignedShift;
  }

  Future<bool> editStartingMeter(
      String pumpId, String name, double reading, String reason) async {
    if (!_roleAllows({UserRole.director})) return false;
    final owner = _syncService.captureOwner;
    if (!await SupabaseRepository.instance
            .editStartingMeter(pumpId, name, reading, reason) ||
        !_syncService.isCurrentOwner(owner)) return false;
    final pump = _nozzles.where((p) => p.id == pumpId).firstOrNull;
    if (pump != null) {
      final index = _nozzles.indexWhere((p) => p.id == pumpId);
      _nozzles[index] = NozzleItem.fromJson({
        ...pump.toJson(),
        'openingReading': reading,
        'displayName': name.trim()
      });
    }
    notifyListeners();
    return true;
  }

  /// Label of the running shift: the type captured when the shift was opened,
  /// falling back to the current time slot for sessions without a shift row.
  String get currentShiftLabel => _sessionShiftType ?? _shiftTypeNow();

  /// Queue the shift_sessions row once per opened session
  void openShiftSession() {
    if (_shiftSessionRowCreated) return;
    _shiftSessionRowCreated = true;
    _sessionShiftType = _shiftTypeNow();
    _shiftOpenedAt = DateTime.now().toIso8601String();
    _syncService.enqueue(
      actionType: SyncActionType.shiftSession,
      payload: {
        'id': currentShiftId,
        'station_id': _currentStationCode,
        'attendant_id': _currentUser.id,
        'shift_type': _shiftTypeNow(),
        'status': 'open',
        'opened_at': _shiftOpenedAt,
      },
    );
  }

  bool _notifPersistenceWired = false;

  /// Persist every posted notification through the offline outbox (A4)
  void _wireNotificationPersistence() {
    if (_notifPersistenceWired) return;
    _notifPersistenceWired = true;
    _notifService.onPosted = (n) {
      _syncService.enqueue(
        actionType: SyncActionType.notification,
        payload: {
          'id': n.id,
          'station_id': currentStationId,
          'title': n.title,
          'message': n.message,
          'type': n.type.name,
          'target_role': n.targetRole?.name,
          'action_route': n.actionRouteName,
          'is_read': n.isRead,
          'created_at': n.timestamp.toIso8601String(),
        },
      );
    };
  }

  // 1c. Forecourt Theme Mode (Night Shift / Sunlight Mode)
  ThemeMode _themeMode = ThemeMode.light;
  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  void toggleTheme() {
    _themeMode =
        _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    notifyListeners();
  }

  // 1b. Attendant shift progress (drives home checklist & flow ordering)
  bool _closingReadingsSubmitted = false;
  bool get closingReadingsSubmitted => _closingReadingsSubmitted;
  bool _remittanceSubmitted = false;
  bool get remittanceSubmitted => _remittanceSubmitted;

  void markClosingReadingsSubmitted() {
    _closingReadingsSubmitted = true;
    notifyListeners();
  }

  void markRemittanceSubmitted() {
    _remittanceSubmitted = true;
    notifyListeners();
  }

  void resetShiftProgress() {
    _closingReadingsSubmitted = false;
    _remittanceSubmitted = false;
    notifyListeners();
  }

  // 2. Active Fuel Prices
  double _pmsPrice = 0;
  double _agoPrice = 0;
  double get pmsPrice => _pmsPrice;
  double get agoPrice => _agoPrice;

  // Station Infrastructure Configuration (§1, §3.1)
  List<Station> _stations = [];
  List<Station> get stations => List.unmodifiable(_stations);

  String _currentStationId = '';
  String get currentStationId => _currentStationId;
  String _currentStationCode = '';
  String get currentStationCode => _currentStationCode;
  String _currentStationName = 'No station selected';
  String get currentStationName => _currentStationName;
  bool _hasInterlockedTanks = false;
  bool get hasInterlockedTanks => _hasInterlockedTanks;

  // 3. Live Nozzles for Forecourt
  late List<NozzleItem> _nozzles;
  List<NozzleItem> get nozzles => _nozzles;

  // 4. Live Tanks
  late List<LiveTankStock> _tanks;
  List<LiveTankStock> get tanks => _tanks;

  // 5. Shift Submissions Queue (for Cashier & Manager)
  final List<ShiftSubmission> _submissions = [];
  List<ShiftSubmission> get submissions => List.unmodifiable(_submissions);

  @visibleForTesting
  void setAssignedShiftForTesting(
      {required List<NozzleItem> pumps, String? shiftId}) {
    if (kReleaseMode) throw StateError('Test fixtures are disabled');
    if (currentUser.role != UserRole.attendant || pumps.isEmpty)
      throw StateError('An attendant and at least one pump are required');
    _currentShiftId = shiftId ?? SupabaseRepository.instance.generateUuid();
    _shiftSessionRowCreated = true;
    _shiftOpenedAt = DateTime.now().toUtc().toIso8601String();
    _sessionShiftType = _shiftTypeNow();
    _closingReadingsSubmitted = false;
    _remittanceSubmitted = false;
    _nozzles = pumps.map((p) => NozzleItem.fromJson(p.toJson())).toList();
    notifyListeners();
  }

  @visibleForTesting
  void setStaffForTesting(List<UserProfile> profiles) {
    if (kReleaseMode) throw StateError('Test fixtures are disabled');
    _staff = List.of(profiles);
    notifyListeners();
  }

  @visibleForTesting
  void addSubmissionForTesting(ShiftSubmission submission) {
    _submissions.add(submission);
    notifyListeners();
  }

  @visibleForTesting
  void setTankDipHistoryForTesting(List<Map<String, dynamic>> rows) {
    _tankDipHistory
      ..clear()
      ..addAll(rows);
    notifyListeners();
  }

  @visibleForTesting
  void clearSubmissionsForTesting() {
    _submissions.clear();
    notifyListeners();
  }

  // 6. Registered Credit Customers & Sales
  late List<CreditCustomer> _creditCustomers;
  List<CreditCustomer> get creditCustomers => _creditCustomers;

  // 7. Branch Expenses
  final List<BranchExpense> _expenses = [];
  List<BranchExpense> get expenses => List.unmodifiable(_expenses);

  @visibleForTesting
  void addExpenseForTesting(BranchExpense expense) {
    _expenses.add(expense);
    notifyListeners();
  }

  @visibleForTesting
  void clearExpensesForTesting() {
    _expenses.clear();
    notifyListeners();
  }

  // 8. Deliveries
  final List<FuelDeliveryRecord> _deliveries = [];
  List<FuelDeliveryRecord> get deliveries => List.unmodifiable(_deliveries);

  // 8b. Historical Tank Dips & Daily Cash Counts
  final List<Map<String, dynamic>> _tankDipHistory = [];
  List<Map<String, dynamic>> get tankDipHistory =>
      List.unmodifiable(_tankDipHistory);

  final List<Map<String, dynamic>> _cashCountHistory = [];
  List<Map<String, dynamic>> get cashCountHistory =>
      List.unmodifiable(_cashCountHistory);

  // 9. Attendant Salary Ledger
  final List<SalaryAdjustment> _salaryAdjustments = [];
  List<SalaryAdjustment> get salaryAdjustments =>
      List.unmodifiable(_salaryAdjustments);

  // 9b. Monthly Payroll Settlements (§4.7)
  final List<MonthlyPayrollSettlement> _payrollSettlements = [];
  List<MonthlyPayrollSettlement> get payrollSettlements =>
      List.unmodifiable(_payrollSettlements);

  // 10. Bank Deposits
  final List<BankDepositRecord> _deposits = [];
  List<BankDepositRecord> get deposits => List.unmodifiable(_deposits);

  @visibleForTesting
  void addDepositForTesting(BankDepositRecord deposit) {
    _deposits.add(deposit);
    notifyListeners();
  }

  @visibleForTesting
  void clearDepositsForTesting() {
    _deposits.clear();
    notifyListeners();
  }

  // 11. Staff & Attendants (§2.1–§2.4)
  List<UserProfile> _staff = [];
  List<UserProfile> get staff => List.unmodifiable(_staff);

  // 12. Intra-Shift Cash Drops & POS Transactions (§2.6, §4.1, §4.4)
  String? _cashSubmissionsLoadError;
  String? get cashSubmissionsLoadError => _cashSubmissionsLoadError;
  final List<InterimCashDrop> _cashDrops = [];
  List<InterimCashDrop> get cashDrops => List.unmodifiable(_cashDrops);

  @visibleForTesting
  void addCashDropForTesting(InterimCashDrop drop) {
    _cashDrops.insert(0, drop);
    notifyListeners();
  }

  @visibleForTesting
  void clearCashDropsForTesting() {
    _cashDrops.clear();
    notifyListeners();
  }

  final List<PosTransaction> _posTransactions = [];
  List<PosTransaction> get posTransactions =>
      List.unmodifiable(_posTransactions);

  // 13. Intra-Shift Credit Sales Records (§4.8)
  final List<ShiftCreditSaleRecord> _creditSalesRecords = [];
  List<ShiftCreditSaleRecord> get creditSalesRecords =>
      List.unmodifiable(_creditSalesRecords);

  /// Total Credit Sales logged by attendant
  double totalAttendantCreditSales([String? attendantId]) {
    final targetId = attendantId ?? _currentUser.id;
    return _creditSalesRecords
        .where((c) => c.attendantId == targetId && c.shiftId == currentShiftId)
        .fold(0.0, (sum, c) => sum + c.amount);
  }

  /// Total acknowledged cash drops for an attendant
  double totalAttendantAcknowledgedDrops(
      [String? attendantId, String? shiftId]) {
    final targetId = attendantId ?? _currentUser.id;
    final targetShiftId = shiftId ??
        (attendantId != null && attendantId != _currentUser.id
            ? null
            : currentShiftId);
    return _cashDrops
        .where((d) =>
            d.attendantId == targetId &&
            (targetShiftId == null || d.shiftId == targetShiftId) &&
            d.isAcknowledged)
        .fold(0.0, (sum, d) => sum + d.amount);
  }

  /// Total pending cash drops awaiting Cashier acknowledgement
  double totalAttendantPendingDrops([String? attendantId, String? shiftId]) {
    final targetId = attendantId ?? _currentUser.id;
    final targetShiftId = shiftId ??
        (attendantId != null && attendantId != _currentUser.id
            ? null
            : currentShiftId);
    return _cashDrops
        .where((d) =>
            d.attendantId == targetId &&
            (targetShiftId == null || d.shiftId == targetShiftId) &&
            !d.isAcknowledged)
        .fold(0.0, (sum, d) => sum + d.amount);
  }

  /// Total POS Card transactions logged by attendant
  double totalAttendantPosCard([String? attendantId]) {
    final targetId = attendantId ?? _currentUser.id;
    return _posTransactions
        .where((p) =>
            p.attendantId == targetId &&
            p.shiftId == currentShiftId &&
            p.paymentChannel == 'pos_card')
        .fold(0.0, (sum, p) => sum + p.amount);
  }

  /// Total POS Transfer transactions logged by attendant
  double totalAttendantPosTransfer([String? attendantId]) {
    final targetId = attendantId ?? _currentUser.id;
    return _posTransactions
        .where((p) =>
            p.attendantId == targetId &&
            p.shiftId == currentShiftId &&
            p.paymentChannel == 'pos_transfer')
        .fold(0.0, (sum, p) => sum + p.amount);
  }

  /// Total Bank Transfer transactions logged by attendant
  double totalAttendantBankTransfer([String? attendantId]) {
    final targetId = attendantId ?? _currentUser.id;
    return _posTransactions
        .where((p) =>
            p.attendantId == targetId &&
            p.shiftId == currentShiftId &&
            p.paymentChannel == 'bank_transfer')
        .fold(0.0, (sum, p) => sum + p.amount);
  }

  /// Total current forecourt sales value across active nozzles
  double get currentForecourtSalesValue {
    return _nozzles.fold(0.0, (sum, n) => sum + n.salesValue);
  }

  /// Live estimated cash in attendant's pouch
  double get attendantEstimatedCashInPouch {
    final sales = currentForecourtSalesValue;
    final drops =
        totalAttendantAcknowledgedDrops() + totalAttendantPendingDrops();
    final nonCash = totalAttendantPosCard() +
        totalAttendantPosTransfer() +
        totalAttendantBankTransfer() +
        totalAttendantCreditSales();
    final balance = sales - (drops + nonCash);
    return balance > 0 ? balance : 0.0;
  }

  // 13. Daily Cash Drawer State
  double _openingCash = 0.0;
  bool _cashCountDirty = false;
  final Map<String, Map<String, dynamic>> _cashRepayments = {};
  DateTime? _cashDateOverride;
  bool _isCashDay(DateTime date) =>
      BusinessDay.key(date) ==
      BusinessDay.key(_cashDateOverride ?? DateTime.now());
  @visibleForTesting
  void setCashBusinessDateForTesting(DateTime? date) {
    _cashDateOverride = date;
  }

  void setOpeningCash(double amount) {
    _requireCashier('Setting the opening cash float');
    if (!amount.isFinite || amount < 0)
      throw ArgumentError('Enter a non-negative opening float.');
    _openingCash = amount;
    _cashCountDirty = true;
    notifyListeners();
  }

  double get openingCash => _openingCash;

  final Map<int, int> _cashCounts = {
    1000: 0,
    500: 0,
    200: 0,
    100: 0,
    50: 0,
    20: 0,
    10: 0,
  };
  Map<int, int> get cashCounts => Map.unmodifiable(_cashCounts);

  void _initDefaultState() {
    // Zero demo data: every live collection starts empty and is populated
    // exclusively from Supabase (see syncWithSupabase). Offline, the app
    // shows honest empty states instead of fabricated stations/meters/staff.
    _nozzles = [];
    _tanks = [];
    _creditCustomers = [];
    _staff = [];
  }

  bool _isSyncingWithRemote = false;
  bool get isSyncingWithRemote => _isSyncingWithRemote;

  /// Pull real-time master data & live records directly from Supabase PostgREST
  Future<void> syncWithSupabase() async {
    final repo = SupabaseRepository.instance;
    if (!repo.isConnected || _isSyncingWithRemote) return;

    // When no staff session is active (e.g. at initial startup or on the login screen),
    // only sync the public station catalog so the tablet/kiosk can bind its station.
    // Private operational tables are protected by RLS and require an authenticated session.
    if (!currentUser.isActive || repo.authUserId == null) {
      _isSyncingWithRemote = true;
      notifyListeners();
      try {
        final remoteStations = await repo.fetchAllStations();
        if (remoteStations.isNotEmpty) {
          _stations = remoteStations;
          final match = _stations.firstWhere(
            (s) => s.code.toUpperCase() == _currentStationCode.toUpperCase(),
            orElse: () => _stations.first,
          );
          if (_currentStationId != match.id) {
            _syncService.bindOwner(
                profileId: _currentUser.id,
                authUserId: repo.authUserId,
                stationId: match.id);
          }
          _currentStationId = match.id;
          _currentStationCode = match.code;
          _currentStationName = match.name;
          _hasInterlockedTanks = match.hasInterlockedTanks;
          repo.setRequestStation(code: match.code, id: match.id);
        }
      } catch (e) {
        debugPrint('Public station discovery handled: ');
      } finally {
        _isSyncingWithRemote = false;
        notifyListeners();
      }
      return;
    }

    _isSyncingWithRemote = true;
    notifyListeners();

    try {
      final policy = await repo.fetchOperationsPolicy();
      if (policy != null) applyOperationsPolicy(policy);
      // 0. Fetch all active stations (§1, §2.1)
      final remoteStations = await repo.fetchAllStations();
      if (remoteStations.isNotEmpty) {
        _stations = remoteStations;
        final match = _stations.firstWhere(
          (s) => s.code.toUpperCase() == _currentStationCode.toUpperCase(),
          orElse: () => _stations.first,
        );
        if (_currentStationId != match.id) {
          _syncService.bindOwner(
              profileId: _currentUser.id,
              authUserId: repo.authUserId,
              stationId: match.id);
        }
        _currentStationId = match.id;
        _currentStationCode = match.code;
        _currentStationName = match.name;
        _hasInterlockedTanks = match.hasInterlockedTanks;
        // Prove the active branch to the database on every request.
        repo.setRequestStation(code: match.code, id: match.id);
      }

      final stationInfo = await repo.fetchStationInfo(_currentStationCode);
      if (stationInfo != null) {
        if (stationInfo['id'] != null &&
            _currentStationId != stationInfo['id']) {
          _currentStationId = stationInfo['id'];
          _syncService.bindOwner(
              profileId: _currentUser.id,
              authUserId: repo.authUserId,
              stationId: _currentStationId);
        }
        _hasInterlockedTanks = stationInfo['has_interlocked_tanks'] ?? false;
        _currentStationName = stationInfo['name'] ?? _currentStationName;
      }

      // Dispatch all independent station queries concurrently for low-latency parallel loading
      final pricesFuture = repo.fetchLivePrices(_currentStationCode);
      final tanksFuture = repo.fetchLiveTanks(_currentStationCode);
      final nozzlesFuture = repo.fetchLiveNozzles(_currentStationCode);
      final customersFuture = repo.fetchCreditLedger(_currentStationCode);
      final expensesFuture = repo.fetchLiveExpenses(_currentStationCode);
      final adjustmentsFuture = repo.fetchShiftAdjustments(currentStationCode);
      final salaryFuture = repo.fetchLiveSalaryAdjustments(_currentStationCode);
      final staffFuture = repo.fetchStationStaff(_currentStationCode);
      final dropsFuture = repo.fetchInterimCashDrops(_currentStationCode);
      final posFuture = repo.fetchShiftPosTransactions(_currentStationCode);
      final depositsFuture = repo.fetchBankDeposits(_currentStationCode);
      final cashAuditFuture = (_currentUser.isActive && _currentUser.role != UserRole.attendant)
          ? repo.fetchCashAuditOpening(currentStationId)
          : Future.value(null);
      final cashRepaymentsFuture = (_currentUser.isActive && _currentUser.role != UserRole.attendant)
          ? repo.fetchCashRepayments(currentStationId)
          : Future.value(<Map<String, dynamic>>[]);
      final cashCountHistoryFuture =
          (_currentUser.isActive && _currentUser.role != UserRole.attendant)
              ? repo.fetchRecentDailyCashCounts(_currentStationCode)
              : Future.value(<Map<String, dynamic>>[]);
      final tankDipHistoryFuture =
          (_currentUser.isActive && _currentUser.role != UserRole.attendant)
              ? repo.fetchTankDipHistory(_currentStationCode)
              : Future.value(<Map<String, dynamic>>[]);
      final deliveryHistoryFuture =
          (_currentUser.isActive && _currentUser.role != UserRole.attendant)
              ? repo.fetchFuelDeliveryHistory(_currentStationCode)
              : Future.value(<Map<String, dynamic>>[]);

      // 1. Fetch live fuel prices
      final prices = await pricesFuture;
      if (prices.containsKey('PMS')) _pmsPrice = prices['PMS']!;
      if (prices.containsKey('AGO')) _agoPrice = prices['AGO']!;

      // 2. Fetch live tanks
      final remoteTanks = await tanksFuture;
      if (remoteTanks.isNotEmpty) {
        _tanks = remoteTanks.map((r) {
          final prodMap = r['fuel_products'] as Map?;
          final prod = prodMap?['code'] ?? 'Unknown';
          final code = r['code'] as String;
          final isInterlocked = r['is_interlocked'] == true;
          return LiveTankStock(
            code: code,
            product: prod as String,
            capacity: (r['capacity_litres'] as num).toDouble(),
            bookStock: (r['calculated_stock_litres'] as num).toDouble(),
            physicalDip: (r['current_dip_litres'] as num).toDouble(),
            lastDipTime:
                DateTime.tryParse(r['last_dip_at']?.toString() ?? '') ??
                    DateTime.fromMillisecondsSinceEpoch(0),
            lastDailyDipAt:
                DateTime.tryParse(r['last_daily_dip_at']?.toString() ?? ''),
            isInterlocked: isInterlocked,
            supplyGroup: r['supply_group'] as String?,
            isActiveSupply: true,
          );
        }).toList();
      }

      // 3. Fetch live nozzles & reconcile active supply
      var remoteNozzles = await nozzlesFuture;
      if (_currentUser.role == UserRole.attendant) {
        final assignedIds = _currentShiftId == null
            ? <String>{}
            : _nozzles.map((p) => p.id).toSet();
        remoteNozzles =
            remoteNozzles.where((p) => assignedIds.contains(p['id'])).toList();
      }
      if (remoteNozzles.isNotEmpty) {
        final activeDrafts = {for (final n in _nozzles) n.id: n};
        // Pumps that are still waiting in the outbox stay visible until the
        // server has them.
        final pendingPumps = _nozzles.where((n) => n.isPendingSync).toList();
        final activeTankCodes = <String>{};
        final remoteIds = <String>{};
        _nozzles = remoteNozzles.map((r) {
          final prodMap = r['fuel_products'] as Map?;
          final prod = prodMap?['code'] ?? 'Unknown';
          final tankMap = r['tanks'] as Map?;
          final tankCode = tankMap?['code'] ?? '';
          activeTankCodes.add(tankCode);
          final numVal = r['nozzle_number'] as int;
          final price = prod == 'PMS' ? _pmsPrice : _agoPrice;
          final id = r['id'] as String;
          remoteIds.add(id);

          return NozzleItem(
            id: id,
            displayName: r['display_name'] as String?,
            nozzleNumber: numVal,
            productName: prod as String,
            tankCode: tankCode as String,
            openingReading: (r['latest_meter_reading'] as num).toDouble(),
            pricePerLitre: price,
            isOpeningConfirmed: false,
          );
        }).toList();

        if (_currentUser.role == UserRole.attendant &&
            _currentShiftId != null) {
          // A remote refresh must never replace the active shift's meter draft.
          for (var i = 0; i < _nozzles.length; i++) {
            final draft = activeDrafts[_nozzles[i].id];
            if (draft != null) _nozzles[i] = draft;
          }
          if (!_remittanceSubmitted && _shiftOpenedAt != null) {
            final directives = await repo.fetchPriceDirectives(
                currentStationId, _shiftOpenedAt!);
            for (final directive in directives) {
              final id = directive['id']?.toString();
              final cutoffs = directive['meter_snapshots'];
              if (id == null ||
                  _appliedPriceIds.contains(id) ||
                  cutoffs is! Map) continue;
              final price = (directive['new_price'] as num?)?.toDouble();
              if (price == null || !price.isFinite || price <= 0) continue;
              for (final pump in _nozzles
                  .where((p) => p.productName == directive['product'])) {
                final cutoff =
                    (cutoffs[pump.nozzleNumber.toString()] as num?)?.toDouble();
                if (cutoff == null || cutoff < pump.openingReading) continue;
                final closing = pump.closingReading;
                pump.applyPriceCutoff(cutoff, price);
                if (closing != null && closing >= cutoff)
                  pump.closingReading = closing;
              }
              _appliedPriceIds.add(id);
            }
          }
        }

        for (final pending in pendingPumps) {
          if (!remoteIds.contains(pending.id)) {
            _nozzles.add(pending);
          }
        }
        _nozzles.sort((a, b) {
          if (a.isPendingSync != b.isPendingSync) {
            return a.isPendingSync ? 1 : -1;
          }
          return a.nozzleNumber.compareTo(b.nozzleNumber);
        });

        // Reconcile active supply on interlocked tanks
        for (final t in _tanks) {
          t.isActiveSupply = activeTankCodes.contains(t.code);
        }
      }

      // 4. Fetch live credit customers
      final remoteCustomers = await customersFuture;
      if (remoteCustomers.isNotEmpty) {
        _creditCustomers = remoteCustomers;
      }

      // 5. Fetch live expenses
      final remoteExpenses = await expensesFuture;
      _expenses.clear();
      for (final e in remoteExpenses) {
        _expenses.add(
          BranchExpense(
            id: e['id'] as String,
            category: e['category'] as String,
            amount: (e['amount'] as num).toDouble(),
            paymentSource: e['payment_source'] ?? 'Cash Drawer',
            description: e['description'] ?? '',
            recordedBy: e['recorded_by_name'] ?? 'Branch Staff',
            recordedByRole: e['recorded_by_role'] ?? 'manager',
            status: e['status'] ?? 'Approved',
            approvedBy: e['approved_by_name'],
            approvedAt: e['approved_at'] != null
                ? DateTime.tryParse(e['approved_at'])
                : null,
            receiptUrl: e['receipt_url'],
            recordedAt:
                DateTime.tryParse(e['created_at'] ?? '') ?? DateTime.now(),
          ),
        );
      }

      // 6. Fetch live salary adjustments
      final remoteAdjustments =
          await adjustmentsFuture;
      if (remoteAdjustments != null) {
        for (final entry in remoteAdjustments) {
          _shiftAdjustments[entry.id] = entry;
        }
      }
      final remoteSalary = await salaryFuture;
      _salaryAdjustments.clear();
      for (final s in remoteSalary) {
        _salaryAdjustments.add(
          SalaryAdjustment(
            id: s['id'] as String,
            attendantId: s['attendant_id']?.toString(),
            stationId: s['station_id']?.toString(),
            attendantName: s['attendant_name'] ?? 'Attendant',
            station: s['station'] ?? s['station_name'] ?? _currentStationName,
            shiftRef: s['shift_ref'] ?? 'Shift',
            amount: (s['amount'] as num).toDouble(),
            status: s['status'] ?? 'Pending Review',
            recordedAt:
                DateTime.tryParse(s['created_at'] ?? '') ?? DateTime.now(),
          ),
        );
      }

      // 7. Fetch live staff profiles (§2.1–§2.4)
      final remoteStaff = await staffFuture;
      if (remoteStaff.isNotEmpty) {
        // Staff onboarded while offline stay on the roster until the server
        // has their profile.
        final pendingStaff = _staff.where((s) => s.isPendingSync).toList();
        final remoteIds = remoteStaff.map((s) => s.id).toSet();
        _staff = remoteStaff;
        final self =
            remoteStaff.where((p) => p.id == _currentUser.id).firstOrNull;
        if (self != null) _currentUser = self;
        for (final pending in pendingStaff) {
          if (!remoteIds.contains(pending.id)) {
            _staff.add(pending);
          }
        }
      }

      // 8. Fetch live interim cash drops (§2.6)
      try {
        final remoteDrops =
            await dropsFuture;
        _cashDrops
          ..clear()
          ..addAll(remoteDrops);
        _cashSubmissionsLoadError = null;
      } catch (_) {
        _cashSubmissionsLoadError =
            'Cash submissions could not load. Previously loaded amounts may be out of date. Connect and retry.';
      }

      // 9. Fetch live in-between POS & bank transfer sales (§4.4)
      final remotePos =
          await posFuture;
      _posTransactions.clear();
      _posTransactions.addAll(remotePos);

      // 10. Fetch live bank deposits (§4.3, §5.5)
      final remoteDeposits = await depositsFuture;
      _deposits.clear();
      _deposits.addAll(remoteDeposits);
      if (_currentUser.isActive && _currentUser.role != UserRole.attendant) {
        final cashSnapshot = await cashAuditFuture;
        if (cashSnapshot != null && !_cashCountDirty) {
          _openingCash =
              (cashSnapshot['opening_cash'] as num?)?.toDouble() ?? 0;
          for (final denomination in _cashCounts.keys) {
            _cashCounts[denomination] =
                (cashSnapshot['count_$denomination'] as num?)?.toInt() ?? 0;
          }
        }
        final receipts = await cashRepaymentsFuture;
        for (final receipt in receipts) {
          _cashRepayments[receipt['id'] as String] = receipt;
        }
      }

      // 11. Fetch remittances read back for the cashier verification queue
      final remoteRemittances =
          await repo.fetchRemittanceRecords(stationCode: _currentStationCode);
      final mergedRemittances = <ShiftSubmission>[];
      for (final row in remoteRemittances) {
        final id = row['id']?.toString();
        if (id == null || id.isEmpty) continue;

        final remoteStatus =
            _remittanceStatusFromRemote(row['status']?.toString());
        final remoteComment = row['cashier_notes']?.toString() ?? '';
        final remoteVerifiedAt = row['verified_at'] != null
            ? DateTime.tryParse(row['verified_at'].toString())
            : null;

        // Reconcile the cashier's decision into the submission that is already
        // on screen. Skipping known rows kept a verified (or flagged) shift
        // showing as pending for the rest of the session.
        final existing = _submissions.where((s) => s.id == id).firstOrNull;
        if (existing != null &&
            existing.cashDeclared ==
                (row['cash_declared'] as num?)?.toDouble()) {
          final remoteDecided = remoteStatus == 'Verified' ||
              remoteStatus == 'Flagged Unresolved';
          final localDecided = existing.status == 'Verified' ||
              existing.status == 'Flagged Unresolved';
          // A decision is always applied; a plain "submitted" never downgrades
          // a decision that has not been synced yet.
          if (remoteDecided || !localDecided) {
            existing.status = remoteStatus;
          }
          if (remoteComment.isNotEmpty) existing.cashierComment = remoteComment;
          if (remoteVerifiedAt != null) existing.verifiedAt = remoteVerifiedAt;
          continue;
        }

        if (existing != null) _submissions.remove(existing);
        final profile = row['profiles'] is Map
            ? Map<String, dynamic>.from(row['profiles'] as Map)
            : null;
        final createdAt =
            DateTime.tryParse(row['created_at']?.toString() ?? '') ??
                DateTime.now();
        final shiftId = row['shift_id']?.toString() ?? id;

        final photos = <String>[];
        final evidence = row['remittance_evidence'];
        if (evidence is List) {
          for (final e in evidence) {
            final ev = e is Map ? Map<String, dynamic>.from(e) : null;
            final channel = ev?['payment_channel']?.toString();
            if (channel == 'credit_requisition' ||
                channel == 'fuel_return_evidence') {
              continue;
            }
            final path = ev?['storage_path']?.toString();
            if (path != null && path.isNotEmpty) photos.add(path);
          }
        }

        mergedRemittances.add(
          ShiftSubmission(
            id: id,
            shiftId: shiftId,
            attendantId: row['attendant_id']?.toString() ?? '',
            attendantName: (profile?['display_name'] ??
                    profile?['full_name'] ??
                    _staff
                        .where((p) => p.id == row['attendant_id'])
                        .firstOrNull
                        ?.displayName ??
                    'Attendant')
                .toString(),
            shiftType: createdAt.toLocal().hour < 14 ? 'Morning' : 'Evening',
            submittedAt: createdAt,
            nozzles: const [],
            expectedSalesValue:
                (row['expected_sales_value'] as num?)?.toDouble() ?? 0,
            approvedPumpExpenses:
                (row['approved_pump_expenses'] as num?)?.toDouble() ?? 0,
            approvedNonSaleFuel:
                (row['approved_non_sale_fuel'] as num?)?.toDouble() ?? 0,
            cashDeclared: (row['cash_declared'] as num?)?.toDouble() ?? 0,
            posCardDeclared:
                (row['pos_card_declared'] as num?)?.toDouble() ?? 0,
            posTransferDeclared:
                (row['pos_transfer_declared'] as num?)?.toDouble() ?? 0,
            bankTransferDeclared:
                (row['bank_transfer_declared'] as num?)?.toDouble() ?? 0,
            creditSalesDeclared:
                (row['credit_sales_declared'] as num?)?.toDouble() ?? 0,
            evidencePhotos: photos,
            cashDrops: _cashDrops.where((d) => d.shiftId == shiftId).toList(),
            posTransactions:
                _posTransactions.where((p) => p.shiftId == shiftId).toList(),
            // cash_declared already includes earlier acknowledged submissions.
            // Show the final remainder, not the full shift cash a second time.
            finalCashHandover:
                ((row['cash_declared'] as num?)?.toDouble() ?? 0) -
                    _cashDrops
                        .where((d) =>
                            d.shiftId == shiftId &&
                            d.attendantId == row['attendant_id'] &&
                            d.isAcknowledged &&
                            !d.createdAt.isAfter(createdAt))
                        .fold(0.0, (sum, d) => sum + d.amount),
            status: remoteStatus,
            cashierComment: remoteComment,
            verifiedAt: row['verified_at'] != null
                ? DateTime.tryParse(row['verified_at'].toString())
                : null,
          ),
        );
      }
      if (mergedRemittances.isNotEmpty) {
        _submissions.insertAll(0, mergedRemittances);
      }

      // 11b. Restore credit sales (§4.8) for both the active shift and any
      // queued shift submissions so the cashier can inspect itemized credit
      // records across all shifts in the review queue.
      final creditShiftIds = <String>{
        if (currentShiftId.trim().isNotEmpty) currentShiftId,
        ..._submissions
            .map((s) => s.shiftId)
            .where((id) => id.trim().isNotEmpty),
      }.toList();
      final remoteCreditSales = await repo.fetchCreditSalesForShifts(
        creditShiftIds,
      );
      final remoteShiftNozzles = await repo.fetchShiftNozzleAssignmentsForShifts(
        creditShiftIds,
      );
      if (remoteShiftNozzles.isNotEmpty) {
        final byShift = <String, List<NozzleItem>>{};
        for (final row in remoteShiftNozzles) {
          final sid = row['shift_id']?.toString() ?? '';
          final nid = row['nozzle_id']?.toString() ?? '';
          if (sid.isEmpty || nid.isEmpty) continue;
          final nMeta = row['nozzles'] is Map
              ? Map<String, dynamic>.from(row['nozzles'] as Map)
              : null;
          final prodMeta = nMeta?['fuel_products'] is Map
              ? Map<String, dynamic>.from(nMeta!['fuel_products'] as Map)
              : null;
          final tankMeta = nMeta?['tanks'] is Map
              ? Map<String, dynamic>.from(nMeta!['tanks'] as Map)
              : null;
          final prod = prodMeta?['code']?.toString() ?? 'PMS';
          final fallbackPrice = prod == 'AGO' ? _agoPrice : _pmsPrice;
          final opening = (row['opening_reading'] as num?)?.toDouble() ?? 0.0;
          final closing = (row['closing_reading'] as num?)?.toDouble();
          byShift.putIfAbsent(sid, () => []).add(
                NozzleItem(
                  id: nid,
                  displayName: nMeta?['display_name']?.toString(),
                  nozzleNumber: (nMeta?['nozzle_number'] as num?)?.toInt() ?? 0,
                  productName: prod,
                  tankCode: tankMeta?['code']?.toString() ?? '',
                  openingReading: opening,
                  closingReading: closing,
                  pricePerLitre:
                      (row['price_per_litre'] as num?)?.toDouble() ??
                          fallbackPrice,
                  isOpeningConfirmed: true,
                ),
              );
        }
        for (var i = 0; i < _submissions.length; i++) {
          final existing = _submissions[i];
          final hydrated = byShift[existing.shiftId];
          if (existing.nozzles.isEmpty &&
              hydrated != null &&
              hydrated.isNotEmpty) {
            hydrated.sort((a, b) => a.nozzleNumber.compareTo(b.nozzleNumber));
            _submissions[i] = ShiftSubmission(
              id: existing.id,
              shiftId: existing.shiftId,
              attendantName: existing.attendantName,
              attendantId: existing.attendantId,
              shiftType: existing.shiftType,
              submittedAt: existing.submittedAt,
              nozzles: hydrated,
              expectedSalesValue: existing.expectedSalesValue,
              approvedPumpExpenses: existing.approvedPumpExpenses,
              approvedNonSaleFuel: existing.approvedNonSaleFuel,
              cashDeclared: existing.cashDeclared,
              posCardDeclared: existing.posCardDeclared,
              posTransferDeclared: existing.posTransferDeclared,
              bankTransferDeclared: existing.bankTransferDeclared,
              creditSalesDeclared: existing.creditSalesDeclared,
              evidencePhotos: existing.evidencePhotos,
              cashDrops: existing.cashDrops,
              posTransactions: existing.posTransactions,
              finalCashHandover: existing.finalCashHandover,
              status: existing.status,
              cashierComment: existing.cashierComment,
              verifiedAt: existing.verifiedAt,
            );
          }
        }
      }
      final remoteCashCounts = await cashCountHistoryFuture;
      if (remoteCashCounts.isNotEmpty) {
        _cashCountHistory
          ..clear()
          ..addAll(remoteCashCounts);
      }
      final remoteTankDips = await tankDipHistoryFuture;
      if (remoteTankDips.isNotEmpty) {
        _tankDipHistory
          ..clear()
          ..addAll(remoteTankDips);
      }
      final remoteDeliveries = await deliveryHistoryFuture;
      for (final row in remoteDeliveries) {
        final delId = row['id']?.toString() ?? '';
        if (delId.isEmpty || _deliveries.any((d) => d.id == delId)) continue;
        final refs = row['waybill_references'];
        _deliveries.add(
          FuelDeliveryRecord(
            id: delId,
            tankCode: row['tank_code']?.toString() ?? '',
            supplier: row['supplier']?.toString() ?? 'Supplier',
            waybillNumber: row['waybill_number']?.toString() ?? '',
            statedLitres: (row['stated_litres'] as num?)?.toDouble() ?? 0.0,
            dipBefore: (row['dip_before'] as num?)?.toDouble() ?? 0.0,
            dipAfter: (row['dip_after'] as num?)?.toDouble() ?? 0.0,
            receivedLitres:
                (row['received_litres'] as num?)?.toDouble() ?? 0.0,
            discrepancy: (row['discrepancy'] as num?)?.toDouble() ?? 0.0,
            purchasePricePerLitre:
                (row['purchase_price'] as num?)?.toDouble() ?? 0.0,
            deliveredAt: DateTime.tryParse(
                  row['created_at']?.toString() ?? '',
                ) ??
                DateTime.now(),
            waybillReferences: refs is List
                ? refs.map((e) => e.toString()).toList()
                : const [],
          ),
        );
      }
      _deliveries.sort((a, b) => b.deliveredAt.compareTo(a.deliveredAt));
      for (final row in remoteCreditSales) {
        final saleId = row['id']?.toString();
        if (saleId == null || saleId.isEmpty) continue;
        if (_creditSalesRecords.any((c) => c.id == saleId)) continue;
        final customerId = row['customer_id']?.toString() ?? '';
        final customer =
            _creditCustomers.where((c) => c.id == customerId).firstOrNull;
        final nozzleId = row['nozzle_id']?.toString();
        final nozzle = _nozzles.where((n) => n.id == nozzleId).firstOrNull;
        _creditSalesRecords.insert(
          0,
          ShiftCreditSaleRecord(
            id: saleId,
            shiftId: row['shift_id']?.toString() ?? currentShiftId,
            attendantId: row['attendant_id']?.toString() ?? '',
            customerId: customerId,
            customerName: customer?.name ?? 'Credit customer',
            nozzleNumber: (row['nozzle_number'] as num?)?.toInt() ??
                nozzle?.nozzleNumber ??
                0,
            pumpId: nozzleId,
            pumpName: nozzle?.label,
            litres: (row['litres'] as num?)?.toDouble() ?? 0.0,
            amount: (row['amount'] as num?)?.toDouble() ??
                (row['total_amount'] as num?)?.toDouble() ??
                0.0,
            vehiclePlate: row['vehicle_number']?.toString() ??
                row['vehicle_reg']?.toString() ??
                '',
            driverName: row['driver_name']?.toString() ?? '',
            recordedAt: DateTime.tryParse(
                  row['created_at']?.toString() ??
                      row['recorded_at']?.toString() ??
                      '',
                ) ??
                DateTime.now(),
          ),
        );
      }

      // 12. Fetch monthly payroll settlements (§4.7)
      final remoteSets = await repo.fetchPayrollSettlements();
      for (final s in remoteSets) {
        if (!_payrollSettlements.any((e) => e.id == s.id)) {
          _payrollSettlements.add(s);
        }
      }

      await refreshBranchCashOutflows();

      // 13. Fetch operational notifications
      final remoteNotifications = await repo.fetchNotifications(
        role: _currentUser.role,
      );
      if (remoteNotifications.isNotEmpty) {
        _notifService.replaceAll(remoteNotifications);
      }
    } catch (e) {
      debugPrint('[Supabase Sync Error]: $e');
    } finally {
      _isSyncingWithRemote = false;
      notifyListeners();
    }
  }

  String _remittanceStatusFromRemote(String? raw) {
    switch (raw) {
      case 'submitted':
        return 'Pending Verification';
      case 'verified':
        return 'Verified';
      case 'flagged_unresolved':
        return 'Flagged Unresolved';
      default:
        return raw ?? 'Pending Verification';
    }
  }

  /// '08 Oct 2026' — mirrors SupabaseRepository date formatting
  String _formatRepaymentDate(DateTime d) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }

  // ---------------------------------------------------------------------------
  // REAL-TIME ACTIONS & RECONCILIATION LOGIC (PHASE 1 & PHASE 2 QUEUING)
  // ---------------------------------------------------------------------------

  /// Attendant confirms opening reading on nozzle
  void confirmOpeningReading(int nozzleNumber) {
    _requireRole({UserRole.attendant}, 'Confirming an opening reading');
    final idx = _nozzles.indexWhere((n) => n.nozzleNumber == nozzleNumber);
    if (idx != -1) {
      _nozzles[idx].isOpeningConfirmed = true;
      notifyListeners();
    }
  }

  /// Record closing readings for current attendant shift
  void recordClosingReadings(Map<int, double> closingReadings) {
    _requireRole({UserRole.attendant}, 'Recording closing readings');
    if (_currentStationCode.isEmpty ||
        _nozzles.isEmpty ||
        _nozzles.any((nozzle) => nozzle.pricePerLitre <= 0)) {
      throw StateError('Station, pumps and retail prices must be configured.');
    }
    final List<Map<String, dynamic>> readingsPayload = [];

    for (var entry in closingReadings.entries) {
      final idx = _nozzles.indexWhere((n) => n.nozzleNumber == entry.key);
      if (idx != -1) {
        _nozzles[idx].closingReading = entry.value;
        readingsPayload.add({
          'pumpId': _nozzles[idx].id,
          'pumpName': _nozzles[idx].label,
          'nozzleNumber': entry.key,
          'openingReading': _nozzles[idx].openingReading,
          'closingReading': entry.value,
          'pricePerLitre': _nozzles[idx].pricePerLitre,
          'carriedLitres': _nozzles[idx].carriedLitres,
          'carriedSalesValue': _nozzles[idx].carriedSalesValue,
        });
      }
    }

    // Queue in Offline Sync Engine
    _syncService.enqueue(
      actionType: SyncActionType.closingReadings,
      payload: {
        'shiftId': currentShiftId,
        'stationCode': _currentStationCode,
        'readings': readingsPayload,
        'attendantId': _currentUser.id,
      },
    );

    notifyListeners();
  }

  /// Submit shift remittance declaration (Pushes directly into Cashier verification queue + Offline Queue)
  void submitRemittance({
    required double cash,
    required double posCard,
    required double posTransfer,
    required double bankTransfer,
    required double credit,
    required List<String> evidencePhotos,
    List<InterimCashDrop>? drops,
    List<PosTransaction>? posTransactions,
    double? finalCashHandover,
  }) {
    _requireRole({UserRole.attendant}, 'Submitting a shift handover');
    final shiftId = currentShiftId;

    // A shift may only be handed over once. Submitting twice would deduct the
    // metered sales from tank stock twice and declare the shift cash twice.
    // While the handover is still awaiting verification the attendant may
    // correct it: the amendment keeps the identity of the first declaration
    // so the server refreshes one row instead of creating a second one.
    final existingIndex = _submissions.indexWhere(
        (s) => s.shiftId == shiftId && s.attendantId == _currentUser.id);
    final existing = existingIndex >= 0 ? _submissions[existingIndex] : null;
    if (existing != null && existing.status != 'Pending Verification') {
      throw StateError(
          'This shift has already been handed over. Ask the cashier to reopen it.');
    }

    final expectedSales = _nozzles.fold(0.0, (s, n) => s + n.salesValue);
    final adjustments = currentShiftAdjustments;
    if (adjustments.hasPending)
      throw StateError('Resolve pending expenses and non-sale fuel first.');
    for (final nozzle in nozzles) {
      final fuelLitres = adjustments.entries
          .where((e) =>
              e.isApproved && e.isFuel && e.nozzleNumber == nozzle.nozzleNumber)
          .fold(0.0, (sum, e) => sum + e.litres);
      if (fuelLitres > nozzle.litresSold)
        throw StateError('Non-sale fuel exceeds metered volume.');
    }
    final totalExpected = expectedSales - adjustments.approvedFuelValue;
    if (totalExpected < 0)
      throw StateError('Non-sale value exceeds metered sales.');
    final submissionId =
        existing?.id ?? SupabaseRepository.instance.generateUuid();

    final attendantDrops = drops ??
        _cashDrops
            .where(
                (d) => d.attendantId == _currentUser.id && d.shiftId == shiftId)
            .toList();
    final attendantPos = posTransactions ??
        _posTransactions
            .where(
                (p) => p.attendantId == _currentUser.id && p.shiftId == shiftId)
            .toList();

    final sub = ShiftSubmission(
      id: submissionId,
      shiftId: shiftId,
      attendantName: _currentUser.displayName,
      attendantId: _currentUser.id,
      shiftType: currentShiftLabel,
      submittedAt: DateTime.now(),
      nozzles: _nozzles.map((n) => NozzleItem.fromJson(n.toJson())).toList(),
      expectedSalesValue: totalExpected,
      approvedPumpExpenses: adjustments.approvedExpenses,
      approvedNonSaleFuel: adjustments.approvedFuelValue,
      cashDeclared: cash,
      posCardDeclared: posCard,
      posTransferDeclared: posTransfer,
      bankTransferDeclared: bankTransfer,
      creditSalesDeclared: credit,
      evidencePhotos: evidencePhotos,
      cashDrops: attendantDrops,
      posTransactions: attendantPos,
      finalCashHandover: finalCashHandover ?? cash,
      status: 'Pending Verification',
    );

    if (existing != null) {
      // An amendment replaces the pending declaration; it never creates a
      // second handover for the same shift.
      _submissions[existingIndex] = sub;
    } else {
      _submissions.insert(0, sub);
    }
    // Connected-tank allocation uses the server's audited switch cutoffs.
    // Keep its last confirmed stock while a declaration is waiting to sync.
    for (final tank in _tanks) {
      if (tank.isInterlocked) continue;
      final current = sub.nozzles
          .where((n) => n.tankCode == tank.code)
          .fold(0.0, (sum, n) => sum + n.litresSold);
      final previous = existing?.nozzles
              .where((n) => n.tankCode == tank.code)
              .fold(0.0, (sum, n) => sum + n.litresSold) ??
          0.0;
      tank.bookStock -= current - previous;
    }

    // Dispatch to Offline Sync Service
    _syncService.enqueue(
      actionType: SyncActionType.remittanceSubmission,
      payload: {
        'id': submissionId,
        'shiftId': shiftId,
        'stationCode': _currentStationCode,
        'attendantId': _currentUser.id,
        'expectedSalesValue': totalExpected,
        'approvedPumpExpenses': sub.approvedPumpExpenses,
        'approvedNonSaleFuel': sub.approvedNonSaleFuel,
        'meteredStock': [
          for (final n in sub.nozzles)
            {
              'tank_code': n.tankCode,
              'nozzle_number': n.nozzleNumber,
              'nozzle_id': n.id,
              'litres': n.litresSold,
            }
        ],
        'cashDeclared': cash,
        'posCardDeclared': posCard,
        'posTransferDeclared': posTransfer,
        'bankTransferDeclared': bankTransfer,
        'creditSalesDeclared': credit,
        'evidencePhotos': sub.evidencePhotos,
        // Declared electronic routes, so the cashier sees which merchant slip
        // belongs to which collection channel.
        'evidenceChannels': [
          if (posCard > 0) 'pos_card',
          if (posTransfer > 0) 'pos_transfer',
          if (bankTransfer > 0) 'bank_transfer',
        ],
      },
    );

    // In-app alert for Cashier
    _notifService.postNotification(
      title: existing == null
          ? 'New Shift Remittance'
          : 'Shift Remittance Corrected',
      message:
          '${_currentUser.displayName} submitted $currentShiftLabel shift remittance (${CurrencyFormatter.formatNaira(totalExpected)}).',
      type: NotificationType.info,
      targetRole: UserRole.cashier,
      actionRouteName: '09 Verify Submission',
    );

    notifyListeners();
  }

  /// Cashier verifies a shift submission
  void verifyShiftSubmission({
    required String submissionId,
    required String cashierComment,
  }) {
    _requireCashier('Verifying a shift handover');
    final submissionIndex =
        _submissions.indexWhere((s) => s.id == submissionId);
    if (submissionIndex < 0) {
      throw StateError('That shift submission is no longer in the queue.');
    }
    final sub = _submissions[submissionIndex];
    final blocker = verificationBlocker(sub, cashierComment);
    if (blocker != null) throw StateError(blocker);
    sub.status = 'Verified';
    sub.cashierComment = cashierComment;
    sub.verifiedAt = DateTime.now();

    _syncService.enqueue(
      actionType: SyncActionType.remittanceVerification,
      payload: {
        'id': submissionId,
        'status': 'verified',
        'cashierNotes': cashierComment,
        'verifiedBy': _currentUser.id,
        'verifiedAt': DateTime.now().toIso8601String(),
      },
    );

    // If there is any shortage or excess, immediately log to Attendant Salary Ledger (§4.6)
    if (!sub.isBalanced) {
      final adj = SalaryAdjustment(
        id: SupabaseRepository.instance.generateUuid(),
        attendantName: sub.attendantName,
        attendantId: sub.attendantId,
        stationId: currentStationId,
        station: _currentStationName,
        shiftRef: '${sub.shiftType} Shift (${sub.id})',
        amount: sub.variance,
        status: 'Pending Review',
        recordedAt: DateTime.now(),
      );
      _salaryAdjustments.insert(0, adj);

      _syncService.enqueue(
        actionType: SyncActionType.shortageAdjustment,
        payload: {
          'id': adj.id,
          'attendant_id': adj.attendantId,
          'station_id': adj.stationId,
          'attendant_name': adj.attendantName,
          'station': adj.station,
          'shift_ref': adj.shiftRef,
          'amount': adj.amount,
          'status': adj.status,
          'recorded_at': DateTime.now().toIso8601String(),
        },
      );
    }

    _notifService.postNotification(
      title: 'Shift Remittance Verified',
      message:
          'Cashier verified ${sub.attendantName}\'s shift. ${CurrencyFormatter.formatNaira(sub.cashDeclared)} added to cash drawer.',
      type: NotificationType.success,
      targetRole: UserRole.manager,
      actionRouteName: '10 Cash Count',
    );

    notifyListeners();
  }

  /// Shared by the final action and its recommendation card. Scope collection
  /// checks to this shift, not every shift belonging to the attendant.
  String? verificationBlocker(ShiftSubmission sub, String comment) {
    if (sub.status == 'Verified') return 'This shift is already verified.';
    if (_cashDrops.any((d) =>
        d.attendantId == sub.attendantId &&
        d.shiftId == sub.shiftId &&
        !d.isAcknowledged)) {
      return 'Acknowledge this shift’s pending cash submissions first.';
    }
    if ((sub.posCardDeclared > 0 ||
            sub.posTransferDeclared > 0 ||
            sub.bankTransferDeclared > 0) &&
        sub.evidencePhotos.isEmpty) {
      return 'Payment evidence is required before verification.';
    }
    if (adjustmentsForShift(sub.shiftId, sub.attendantId)
        .any((e) => e.isPending)) {
      return 'Resolve this shift’s pending adjustments first.';
    }
    if (!sub.isBalanced && comment.trim().isEmpty) {
      return 'Explain the shift difference before verifying.';
    }
    return null;
  }

  /// Cashier flags shift submission as unresolved
  void flagShiftUnresolved({
    required String submissionId,
    required String cashierComment,
  }) {
    _requireCashier('Flagging an unresolved shift');
    final submissionIndex =
        _submissions.indexWhere((s) => s.id == submissionId);
    if (submissionIndex < 0) {
      throw StateError('That shift submission is no longer in the queue.');
    }
    final sub = _submissions[submissionIndex];
    sub.status = 'Flagged Unresolved';
    sub.cashierComment = cashierComment;

    _syncService.enqueue(
      actionType: SyncActionType.remittanceVerification,
      payload: {
        'id': submissionId,
        'status': 'flagged_unresolved',
        'cashierNotes': cashierComment,
        'verifiedBy': _currentUser.id,
        'verifiedAt': DateTime.now().toIso8601String(),
      },
    );

    final flaggedAdj = SalaryAdjustment(
      id: SupabaseRepository.instance.generateUuid(),
      attendantName: sub.attendantName,
      attendantId: sub.attendantId,
      stationId: currentStationId,
      station: _currentStationName,
      shiftRef: '${sub.shiftType} Shift (${sub.id})',
      amount: sub.variance,
      status: 'Pending Review',
      recordedAt: DateTime.now(),
    );
    _salaryAdjustments.insert(0, flaggedAdj);

    _syncService.enqueue(
      actionType: SyncActionType.shortageAdjustment,
      payload: {
        'id': flaggedAdj.id,
        'attendant_id': flaggedAdj.attendantId,
        'station_id': flaggedAdj.stationId,
        'attendant_name': flaggedAdj.attendantName,
        'station': flaggedAdj.station,
        'shift_ref': flaggedAdj.shiftRef,
        'amount': flaggedAdj.amount,
        'status': flaggedAdj.status,
        'recorded_at': DateTime.now().toIso8601String(),
      },
    );

    _notifService.postNotification(
      title: 'Shift Shortage Flagged',
      message:
          'Shortfall of ${CurrencyFormatter.formatVariance(sub.variance)} flagged on ${sub.attendantName}\'s shift. Awaiting Director review.',
      type: NotificationType.critical,
      targetRole: UserRole.director,
      actionRouteName: '19 Salary Deductions',
    );

    notifyListeners();
  }

  /// Add Credit Sale at pump (§4.8)
  void recordCreditSale({
    required String customerId,
    required int nozzleNumber,
    required double litres,
    required String vehiclePlate,
    required String driverName,
    List<String> evidencePhotos = const [],
  }) {
    _requireRole({UserRole.attendant}, 'Recording a credit sale');
    final customer =
        _creditCustomers.where((c) => c.id == customerId).firstOrNull;
    if (customer == null) {
      throw StateError('That credit account is no longer available.');
    }
    if (customer.requiresRequisitionSlip && evidencePhotos.isEmpty) {
      throw StateError(
          'This customer needs a photo of the signed requisition slip.');
    }
    final nozzle =
        _nozzles.where((n) => n.nozzleNumber == nozzleNumber).firstOrNull;
    if (nozzle == null) {
      throw StateError('That pump is no longer available.');
    }
    if (_currentStationCode.isEmpty || nozzle.pricePerLitre <= 0) {
      throw StateError(
          'Configure a station and retail price before recording a credit sale.');
    }
    final saleValue = litres * nozzle.pricePerLitre;

    // Update customer's outstanding balance
    final idx = _creditCustomers.indexWhere((c) => c.id == customerId);
    _creditCustomers[idx] = customer.copyWith(
      outstanding: customer.outstanding + saleValue,
      status: CustomerCreditStatus.current,
    );

    // Record intra-shift credit sale for attendant reconciliation (§4.8).
    // The row id is the uuid the server row will carry, so the local record
    // and the persisted row are the same record (and a restart can restore it).
    final saleId = SupabaseRepository.instance.generateUuid();
    _creditSalesRecords.insert(
      0,
      ShiftCreditSaleRecord(
        id: saleId,
        shiftId: currentShiftId,
        attendantId: _currentUser.id,
        customerId: customerId,
        customerName: customer.name,
        nozzleNumber: nozzleNumber,
        pumpId: nozzle.id,
        pumpName: nozzle.label,
        litres: litres,
        amount: saleValue,
        vehiclePlate: vehiclePlate,
        driverName: driverName,
        recordedAt: DateTime.now(),
      ),
    );

    // Queue in Offline Sync Engine
    _syncService.enqueue(
      actionType: SyncActionType.creditSale,
      payload: {
        'id': saleId,
        'attendantId': _currentUser.id,
        'customerId': customerId,
        'customerName': customer.name,
        'nozzleNumber': nozzleNumber,
        'pumpId': nozzle.id,
        'pumpName': nozzle.label,
        'stationCode': currentStationCode,
        'shiftId': currentShiftId,
        'litres': litres,
        'totalAmount': saleValue,
        'vehicleReg': vehiclePlate,
        'driverName': driverName,
        'evidencePhotos': evidencePhotos,
      },
    );

    notifyListeners();
  }

  /// Record a credit repayment against a customer's outstanding balance (§4.8)
  void recordCreditRepayment({
    required String customerId,
    required double amount,
  }) {
    _requireCashier('Recording a credit repayment');
    if (!amount.isFinite || amount <= 0)
      throw ArgumentError('Enter a positive repayment.');

    final repaymentId = SupabaseRepository.instance.generateUuid();
    final idx = _creditCustomers.indexWhere((c) => c.id == customerId);
    if (idx < 0 || amount > _creditCustomers[idx].outstanding) {
      throw ArgumentError(
          'Repayment exceeds the customer balance or customer is unavailable.');
    }
    if (idx != -1) {
      final c = _creditCustomers[idx];
      _creditCustomers[idx] = c.copyWith(
        outstanding:
            (c.outstanding - amount).clamp(0, double.infinity).toDouble(),
        lastRepayment: _formatRepaymentDate(DateTime.now()),
      );
    }

    _cashRepayments[repaymentId] = {
      'id': repaymentId,
      'amount': amount,
      'created_at': DateTime.now().toUtc().toIso8601String()
    };
    _syncService.enqueue(
      actionType: SyncActionType.creditRepayment,
      payload: {
        'id': repaymentId,
        'stationId': currentStationId,
        'recordedBy': currentUser.id,
        'customerId': customerId,
        'amount': amount,
        'paymentMethod': 'cash',
      },
    );

    notifyListeners();
  }

  /// Record Branch Expense with Cashier/Manager Approval Workflow (§5.1, §5.2)
  void recordExpense({
    required String category,
    required double amount,
    required String paymentSource,
    required String description,
    String? receiptUrl,
    bool requiresApproval = false,
  }) {
    final policy = _operationsPolicy;
    if (policy == null)
      throw StateError(
          'Operational policy is unavailable. Ask your administrator to configure it.');
    if (!_currentUser.isActive ||
        ![UserRole.cashier, UserRole.manager, UserRole.director]
            .contains(_currentUser.role) ||
        !amount.isFinite ||
        amount <= 0 ||
        !policy.expenseCategories.contains(category)) {
      throw ArgumentError('Invalid or unauthorized expense');
    }
    final expId = 'EXP-${DateTime.now().millisecondsSinceEpoch}';
    final isCashier = _currentUser.role == UserRole.cashier;
    final isDirector = _currentUser.role == UserRole.director;

    String initialStatus;
    String? approver;
    DateTime? approvedTime;

    if (isDirector) {
      initialStatus = 'Approved';
      approver = _currentUser.displayName;
      approvedTime = DateTime.now();
    } else if (isCashier) {
      if (requiresApproval || amount > policy.cashierApprovalLimit) {
        initialStatus = 'Pending Approval';
      } else {
        initialStatus = 'Approved';
        approver = 'Automatic policy approval (revision ${policy.revision})';
        approvedTime = DateTime.now();
      }
    } else {
      // Manager
      if (amount > policy.managerApprovalLimit) {
        initialStatus =
            'Pending Approval'; // High-value branch expense requires Admin/Director sign-off
      } else {
        initialStatus = 'Approved';
        approver = _currentUser.displayName;
        approvedTime = DateTime.now();
      }
    }

    final newExpense = BranchExpense(
      id: expId,
      category: category,
      amount: amount,
      paymentSource: paymentSource,
      description: description,
      recordedBy: _currentUser.displayName,
      recordedByRole: _currentUser.role.name,
      status: initialStatus,
      approvedBy: approver,
      approvedAt: approvedTime,
      receiptUrl: receiptUrl,
      recordedAt: DateTime.now(),
    );

    _expenses.insert(0, newExpense);

    // Queue in Offline Sync Engine
    _syncService.enqueue(
      actionType: SyncActionType.branchExpense,
      payload: {
        'id': expId,
        'category': category,
        'amount': amount,
        'payment_source':
            (paymentSource == 'Cash Drawer' || paymentSource == 'sales_cash')
                ? 'sales_cash'
                : 'bank_transfer',
        'description': description,
        'status': initialStatus,
        'recorded_by': _currentUser.displayName,
        'approved_by': approver,
        'receipt_url': receiptUrl,
        'station_id': _currentStationCode,
      },
    );

    if (initialStatus == 'Pending Approval') {
      _notifService.postNotification(
        title: 'EXPENSE APPROVAL REQUIRED',
        message:
            '${_currentUser.displayName} recorded ${CurrencyFormatter.formatNaira(amount)} for $category requiring approval.',
        type: NotificationType.warning,
        targetRole: UserRole.manager,
        actionRouteName: '17 Manager Dashboard',
      );
    }

    notifyListeners();
  }

  bool approveExpense({
    required String expenseId,
    String? approverNotes,
  }) {
    final idx = _expenses.indexWhere((e) => e.id == expenseId);
    final policy = _operationsPolicy;
    if (!_currentUser.isActive ||
        policy == null ||
        idx < 0 ||
        !_expenses[idx].isPending ||
        (_currentUser.role != UserRole.manager &&
            _currentUser.role != UserRole.director) ||
        (_currentUser.role == UserRole.manager &&
            _expenses[idx].amount > policy.managerApprovalLimit)) return false;
    if (idx != -1) {
      _expenses[idx].status = 'Approved';
      _expenses[idx].approvedBy = _currentUser.displayName;
      _expenses[idx].approvedAt = DateTime.now();

      _syncService.enqueue(
        actionType: SyncActionType.branchExpense,
        payload: {
          'id': expenseId,
          'status': 'Approved',
          'approved_by': _currentUser.displayName,
          'approved_at': DateTime.now().toIso8601String(),
          'notes': approverNotes,
        },
      );

      _notifService.postNotification(
        title: 'EXPENSE APPROVED',
        message:
            'Expense of ${CurrencyFormatter.formatNaira(_expenses[idx].amount)} approved by ${_currentUser.displayName}.',
        type: NotificationType.info,
        targetRole: UserRole.manager,
      );

      notifyListeners();
      return true;
    }
    return false;
  }

  bool rejectExpense({
    required String expenseId,
    required String reason,
  }) {
    final idx = _expenses.indexWhere((e) => e.id == expenseId);
    final policy = _operationsPolicy;
    if (!_currentUser.isActive ||
        policy == null ||
        idx < 0 ||
        reason.trim().isEmpty ||
        !_expenses[idx].isPending ||
        (_currentUser.role != UserRole.manager &&
            _currentUser.role != UserRole.director) ||
        (_currentUser.role == UserRole.manager &&
            _expenses[idx].amount > policy.managerApprovalLimit)) return false;
    if (idx != -1) {
      _expenses[idx].status = 'Rejected';
      _expenses[idx].approvedBy =
          'Rejected by ${_currentUser.displayName}: $reason';
      _expenses[idx].approvedAt = DateTime.now();

      // A rejection is a decision: it must reach the ledger, otherwise the
      // approver's answer is lost on the next sync.
      _syncService.enqueue(
        actionType: SyncActionType.branchExpense,
        payload: {
          'id': expenseId,
          'status': 'Rejected',
          'approved_by': _currentUser.displayName,
          'approved_at': DateTime.now().toIso8601String(),
          'notes': reason,
        },
      );

      _notifService.postNotification(
        title: 'EXPENSE REJECTED',
        message:
            'Expense of ${CurrencyFormatter.formatNaira(_expenses[idx].amount)} rejected: $reason.',
        type: NotificationType.critical,
        targetRole: UserRole.manager,
      );

      notifyListeners();
      return true;
    }
    return false;
  }

  /// Record Fuel Delivery (§3.7)
  void recordFuelDelivery({
    required String tankCode,
    required String supplier,
    required String waybillNumber,
    required double statedLitres,
    required double dipBefore,
    required double dipAfter,
    required double purchasePrice,
    List<String> waybillReferences = const [],
  }) {
    _requireRole(
        {UserRole.manager, UserRole.director}, 'Recording a fuel delivery');
    final target = _tanks.where((t) => t.code == tankCode).firstOrNull;
    if (target == null ||
        supplier.trim().isEmpty ||
        waybillNumber.trim().isEmpty ||
        ![statedLitres, dipBefore, dipAfter, purchasePrice]
            .every((v) => v.isFinite) ||
        statedLitres <= 0 ||
        purchasePrice <= 0 ||
        dipBefore < 0 ||
        dipAfter <= dipBefore ||
        dipAfter > target.capacity) {
      throw ArgumentError(
          'Enter valid delivery details and tank measurements.');
    }
    final received = (dipAfter > dipBefore) ? (dipAfter - dipBefore) : 0.0;
    final discrepancy = received - statedLitres;
    final delId = 'DEL-${DateTime.now().millisecondsSinceEpoch}';

    _deliveries.insert(
      0,
      FuelDeliveryRecord(
        id: delId,
        tankCode: tankCode,
        supplier: supplier,
        waybillNumber: waybillNumber,
        statedLitres: statedLitres,
        dipBefore: dipBefore,
        dipAfter: dipAfter,
        receivedLitres: received,
        discrepancy: discrepancy,
        purchasePricePerLitre: purchasePrice,
        deliveredAt: DateTime.now(),
        waybillReferences: List.unmodifiable(waybillReferences),
      ),
    );

    // Update tank book stock and physical dip
    final tank = _tanks.where((t) => t.code == tankCode).firstOrNull;
    if (tank == null) {
      throw StateError('That tank is no longer configured at this station.');
    }
    tank.bookStock += received;
    tank.physicalDip = dipAfter;
    tank.lastDipTime = DateTime.now();

    // Delivery and inventory movement are committed in one server transaction.
    // Queue in Offline Sync Engine
    _syncService.enqueue(
      actionType: SyncActionType.fuelDelivery,
      payload: {
        'id': delId,
        'tank_code': tankCode,
        'supplier': supplier,
        'waybill_number': waybillNumber,
        'stated_litres': statedLitres,
        'dip_before': dipBefore,
        'dip_after': dipAfter,
        'received_litres': received,
        'discrepancy': discrepancy,
        'purchase_price': purchasePrice,
        'waybill_references': waybillReferences,
        'station_id': _currentStationId,
      },
    );

    _notifService.postNotification(
      title: 'Tanker Fuel Discharged',
      message:
          '${CurrencyFormatter.formatLitres(received)} delivered to Tank $tankCode from $supplier (Waybill: $waybillNumber).',
      type: NotificationType.info,
      targetRole: UserRole.director,
      actionRouteName: '13 Fuel Delivery (Waybill)',
    );

    notifyListeners();
  }

  /// A dip-to-dip difference larger than this (either way) is flagged.
  static const double dipCheckToleranceLitres = 20;

  /// Latest saved dip for a tank. History is kept newest first.
  Map<String, dynamic>? lastDipFor(String tankCode) => _tankDipHistory
      .where((r) =>
          r['tank_code'] == tankCode &&
          r['physical_dip_litres'] is num &&
          r['book_stock_litres'] is num)
      .firstOrNull;

  /// Stock the next dip should show: the previous dip, moved by everything
  /// recorded since (closing readings, deliveries, returns). Null before the
  /// first dip on a tank. The server makes the same calculation when saving.
  double? expectedDipLitres(String tankCode, double currentBookStock) {
    final last = lastDipFor(tankCode);
    if (last == null) return null;
    return (last['physical_dip_litres'] as num).toDouble() +
        (currentBookStock - (last['book_stock_litres'] as num).toDouble());
  }

  /// Difference recorded by the latest dip check on a tank, if any.
  double? latestDipCheckDifference(String tankCode) =>
      (lastDipFor(tankCode)?['dip_to_dip_difference_litres'] as num?)
          ?.toDouble();

  /// True when the latest dip on this tank was outside the dip-check tolerance.
  bool dipCheckFlagged(LiveTankStock tank) =>
      (latestDipCheckDifference(tank.code)?.abs() ?? 0) >
      dipCheckToleranceLitres;

  /// Record Tank Dip Audit (§3.2, §3.3)
  Future<void> recordTankDipAudit({
    required String tankCode,
    required double physicalDipLitres,
    required double dipStickCm,
  }) async {
    _requireRole({UserRole.manager}, 'Recording a tank dip audit');
    final tank = _tanks.where((t) => t.code == tankCode).firstOrNull;
    if (tank == null) {
      throw StateError('That tank is no longer configured at this station.');
    }
    if (!physicalDipLitres.isFinite ||
        physicalDipLitres < 0 ||
        physicalDipLitres > tank.capacity ||
        !dipStickCm.isFinite ||
        dipStickCm < 0) {
      throw ArgumentError(
          'Enter a valid measured dip within the tank capacity.');
    }
    final owner = _syncService.captureOwner;
    final measuredAt = DateTime.now();
    final previous = lastDipFor(tankCode);
    final expected = expectedDipLitres(tankCode, tank.bookStock);
    final dipDifference =
        expected == null ? null : physicalDipLitres - expected;
    await _syncService.enqueue(
      actionType: SyncActionType.tankDipAudit,
      payload: {
        'id': SupabaseRepository.instance.generateUuid(),
        'station_id': currentStationId,
        'tank_code': tankCode,
        'physical_dip_litres': physicalDipLitres,
        'dip_stick_cm': dipStickCm,
        'book_stock_litres': tank.bookStock,
        'variance_litres': physicalDipLitres - tank.bookStock,
        'recorded_at': measuredAt.toUtc().toIso8601String(),
      },
    );

    if (!_syncService.isCurrentOwner(owner)) return;
    tank.physicalDip = physicalDipLitres;
    tank.lastDipTime = measuredAt;
    _tankDipHistory.insert(0, {
      'tank_code': tankCode,
      'product': tank.product,
      'physical_dip_litres': physicalDipLitres,
      'dip_stick_cm': dipStickCm,
      'book_stock_litres': tank.bookStock,
      'variance_litres': physicalDipLitres - tank.bookStock,
      if (previous != null) ...{
        'previous_dip_litres': previous['physical_dip_litres'],
        'previous_dip_at': previous['recorded_at'],
        'expected_litres': expected,
        'dip_to_dip_difference_litres': dipDifference,
      },
      'recorded_at': measuredAt.toIso8601String(),
    });

    if (dipDifference != null &&
        dipDifference.abs() > dipCheckToleranceLitres) {
      final short = dipDifference < 0;
      _notifService.postNotification(
        title: short
            ? 'Dip check: $tankCode is short'
            : 'Dip check: $tankCode has excess',
        message:
            '$tankCode (${tank.product}) measured ${physicalDipLitres.toStringAsFixed(0)} L. '
            'Expected ${expected!.toStringAsFixed(0)} L from the last dip and recorded sales: '
            '${short ? 'short' : 'excess'} by ${dipDifference.abs().toStringAsFixed(0)} L.',
        type: short ? NotificationType.critical : NotificationType.warning,
        targetRole: UserRole.manager,
        actionRouteName: '12 Tank Dip Audit',
      );
    }

    notifyListeners();
  }

  /// Record Fuel Return to Tank (§3.5)
  void recordFuelReturn({
    required String tankCode,
    required double litres,
    required String reason,
    List<String> evidencePhotos = const [],
  }) {
    final nozzle = nozzles.where((n) => n.tankCode == tankCode).firstOrNull;
    if (nozzle == null)
      throw StateError('A metered pump is required for a calibration return.');
    recordShiftAdjustment(
        kind: ShiftAdjustmentKind.calibrationReturn,
        nozzleNumber: nozzle.nozzleNumber,
        litres: litres,
        reason: reason,
        evidence: evidencePhotos);
  }

  /// Authorize Retail Price Change & Capture Meter Snapshots (§2.8, §2.9)
  void authorizePriceChange({
    required String product,
    required double newPrice,
    required String reason,
    required Map<int, double> meterSnapshots,
  }) {
    _requireRole(
        {UserRole.manager, UserRole.director}, 'Changing a pump price');
    // Managers change prices only at their own station; the server enforces
    // the same boundary and records who made the change.
    if (currentUser.role == UserRole.manager &&
        currentUser.stationId != _currentStationId) {
      throw StateError('Managers can only change prices at their own station.');
    }
    if (!newPrice.isFinite ||
        newPrice <= 0 ||
        !{'PMS', 'AGO'}.contains(product)) {
      throw ArgumentError('Invalid product or retail price.');
    }
    final affected = _nozzles.where((n) => n.productName == product).toList();
    for (final n in affected) {
      final cutoff = meterSnapshots[n.nozzleNumber];
      if (cutoff == null ||
          !cutoff.isFinite ||
          cutoff < n.openingReading ||
          (n.closingReading != null && cutoff < n.closingReading!)) {
        throw ArgumentError(
            'Enter a valid, non-decreasing cutoff for every affected pump.');
      }
    }
    for (final n in affected) {
      n.applyPriceCutoff(meterSnapshots[n.nozzleNumber]!, newPrice);
    }
    if (product == 'PMS') {
      _pmsPrice = newPrice;
    } else {
      _agoPrice = newPrice;
    }

    _syncService.enqueue(
      actionType: SyncActionType.priceChange,
      payload: {
        'id': SupabaseRepository.instance.generateUuid(),
        // fuel_prices.station_id is the branch uuid: without it the directive
        // row is invisible to every reader.
        'station_id': _currentStationId,
        'product': product,
        'new_price': newPrice,
        'reason': reason,
        'meter_snapshots':
            meterSnapshots.map((k, v) => MapEntry(k.toString(), v)),
        'authorized_at': DateTime.now().toIso8601String(),
      },
    );

    // High-priority broadcast to all staff
    _notifService.postNotification(
      title: 'Pump price changed',
      message:
          '$product pump price is now ${CurrencyFormatter.formatNaira(newPrice)}/L at $_currentStationName (by ${currentUser.displayName}).',
      type: NotificationType.critical,
      actionRouteName: '18 Fuel prices',
    );

    notifyListeners();
  }

  /// Legacy local ids ('DISC-…') have no uuid row in
  /// attendant_salary_adjustments — never queue those for sync.
  static final RegExp _uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

  void _enqueueShortageStatusUpdate(SalaryAdjustment adj, {String? reason}) {
    if (!_uuidPattern.hasMatch(adj.id)) return;
    _syncService.enqueue(
      actionType: SyncActionType.shortageAdjustment,
      payload: {
        'id': adj.id,
        'attendant_id': adj.attendantId,
        'station_id': adj.stationId,
        'attendant_name': adj.attendantName,
        'station': adj.station,
        'shift_ref': adj.shiftRef,
        'amount': adj.amount,
        'status': adj.status,
        if (reason != null) 'decision_notes': reason,
        'recorded_at': adj.recordedAt.toIso8601String(),
      },
    );
  }

  /// Director approves salary deduction
  void approveSalaryDeduction(String adjustmentId) {
    _requireRole({UserRole.director}, 'Approving a salary deduction');
    final adj =
        _salaryAdjustments.where((a) => a.id == adjustmentId).firstOrNull;
    if (adj == null) {
      throw StateError('That salary adjustment is no longer in the ledger.');
    }
    adj.status = 'Salary Deduction Approved';

    _enqueueShortageStatusUpdate(adj);

    notifyListeners();
  }

  /// Director waives attendant shortage
  void waiveShortage(String adjustmentId, {String reason = ''}) {
    _requireRole({UserRole.director}, 'Waiving an attendant shortage');
    if (reason.trim().length < 3) {
      throw ArgumentError('Explain why this shortage is being waived.');
    }
    final adj =
        _salaryAdjustments.where((a) => a.id == adjustmentId).firstOrNull;
    if (adj == null) {
      throw StateError('That salary adjustment is no longer in the ledger.');
    }
    if (adj.status.startsWith('Settled in Payroll')) {
      throw StateError(
          'This difference is already included in settled payroll.');
    }
    adj.status = 'Waived by Director';

    _enqueueShortageStatusUpdate(adj, reason: reason.trim());

    notifyListeners();
  }

  /// Process Monthly Payroll Settlement for an Attendant (§4.6, §4.7)
  MonthlyPayrollSettlement processMonthlyPayrollSettlement({
    required String attendantId,
    required String attendantName,
    required String stationName,
    required String monthYear,
    required double baseSalary,
    required String settledBy,
  }) {
    _requireRole({UserRole.director}, 'Settling monthly payroll');
    final period = DateFormat('MMMM yyyy').parseStrict(monthYear);
    if (_payrollSettlements.any((s) =>
        s.attendantId == attendantId &&
        s.monthYear == monthYear &&
        s.stationName == stationName)) {
      throw StateError(
          'Payroll is already queued or settled for this staff member and month.');
    }
    final approvedAdjustments = _salaryAdjustments
        .where((adj) =>
            adj.attendantId == attendantId &&
            adj.stationId == currentStationId &&
            adj.recordedAt.year == period.year &&
            adj.recordedAt.month == period.month &&
            adj.status == 'Salary Deduction Approved')
        .toList();

    double totalShortages = 0.0;
    double totalExcesses = 0.0;
    for (var adj in approvedAdjustments) {
      if (adj.amount < 0) {
        totalShortages += adj.amount.abs();
      } else {
        totalExcesses += adj.amount;
      }
      adj.status = 'Settled in Payroll ($monthYear)';
      // The ledger row has to carry the settled status too, otherwise the
      // deduction stays "approved" on the server and is paid out again.
    }

    final netCalculated = (baseSalary - totalShortages + totalExcesses);
    final netPayable = netCalculated > 0 ? netCalculated : 0.0;
    final carriedDeficit = netCalculated < 0 ? netCalculated.abs() : 0.0;

    final settlement = MonthlyPayrollSettlement(
      id: SupabaseRepository.instance.generateUuid(),
      attendantId: attendantId,
      attendantName: attendantName,
      stationName: stationName,
      monthYear: monthYear,
      baseSalary: baseSalary,
      totalShortagesDeducted: totalShortages,
      totalExcessesCredited: totalExcesses,
      netPayable: netPayable,
      carriedDeficit: carriedDeficit,
      shortfallShiftCount: approvedAdjustments.length,
      settledBy: settledBy,
      settledAt: DateTime.now(),
    );

    _payrollSettlements.insert(0, settlement);

    _syncService.enqueue(
      actionType: SyncActionType.salaryAdjustment,
      payload: {
        ...settlement.toJson(),
        'station_id': currentStationId,
        'period_start': DateFormat('yyyy-MM-dd').format(period),
        'adjustment_ids': approvedAdjustments.map((a) => a.id).toList()
      },
    );

    _notifService.postNotification(
      title: 'Monthly Payroll Settled ($monthYear)',
      message:
          'Attendant $attendantName settled. Base: ${CurrencyFormatter.formatNaira(baseSalary)} | Shortages: -${CurrencyFormatter.formatNaira(totalShortages)} | Net: ${CurrencyFormatter.formatNaira(netPayable)}',
      type: NotificationType.success,
      targetRole: UserRole.director,
      actionRouteName: '19 Salary Ledger',
    );

    notifyListeners();
    return settlement;
  }

  /// Bulk Process Monthly Payroll Settlement for all Attendants (§4.7)
  List<MonthlyPayrollSettlement> processAllAttendantsPayroll({
    required String monthYear,
    required String settledBy,
  }) {
    _requireRole({UserRole.director}, 'Settling monthly payroll');
    final attendantStaff =
        _staff.where((s) => s.role == UserRole.attendant).toList();
    final List<MonthlyPayrollSettlement> results = [];

    // Process attendants with a Director-configured base salary (no fabricated fallback)
    for (var att in attendantStaff) {
      if (att.baseSalary <= 0)
        continue; // Awaiting Director — base salary not set yet
      final settlement = processMonthlyPayrollSettlement(
        attendantId: att.id,
        attendantName: att.displayName,
        stationName:
            att.stationName.isNotEmpty ? att.stationName : _currentStationName,
        monthYear: monthYear,
        baseSalary: att.baseSalary,
        settledBy: settledBy,
      );
      results.add(settlement);
    }

    notifyListeners();
    return results;
  }

  /// Record handover of cash for commercial bank deposit (§4.3, §5.4, §5.5)
  Future<BankDepositRecord?> recordBankDeposit({
    required double amount,
    required String bankName,
    required String bearerName,
    String? tellerNumber,
    String? slipUrl,
    String? notes,
  }) async {
    if (!currentUser.canActAsCashier) {
      return null;
    }
    final repo = SupabaseRepository.instance;
    final dep = await repo.recordBankDeposit(
      stationCode: _currentStationCode,
      stationName: _currentStationName,
      amount: amount,
      bankName: bankName,
      bearerName: bearerName,
      tellerNumber: tellerNumber,
      slipUrl: slipUrl,
      notes: notes,
    );

    if (dep != null) {
      _deposits.removeWhere((d) => d.id == dep.id);
      _deposits.insert(0, dep);

      // Offline: the repo returned a local-only record — queue the handover
      // so it lands in bank_deposits when connectivity returns.
      if (!repo.isConnected) {
        _syncService.enqueue(
          actionType: SyncActionType.bankDepositRecord,
          payload: dep.toJson(),
        );
      }

      _notifService.postNotification(
        title: 'Bank Remittance Handed Over',
        message:
            '$bearerName handed over ${CurrencyFormatter.formatNaira(amount)} for deposit into $bankName. Awaiting Director alert match.',
        type: NotificationType.warning,
        targetRole: UserRole.director,
        actionRouteName: '20 Bank Deposits',
      );

      notifyListeners();
    }
    return dep;
  }

  /// Director confirms bank deposit against commercial bank credit alert (§4.3, §5.5)
  Future<bool> confirmBankDeposit(String depositId,
      [String? directorNotes]) async {
    if (_currentUser.role != UserRole.director || !_currentUser.isActive)
      return false;
    final index = _deposits.indexWhere((d) => d.id == depositId);
    if (index < 0) return false;
    final deposit = _deposits[index];
    if (deposit.isConfirmed) return true;
    // A deposit that was flagged for a discrepancy must never be confirmed:
    // the two-custody trail has to resolve the flag first.
    if (deposit.status == 'discrepancy') return false;
    final ok = await SupabaseRepository.instance.confirmBankDeposit(
        depositId: depositId,
        directorId: _currentUser.id,
        directorNotes: directorNotes);
    if (!ok) return false;
    deposit.isConfirmed = true;
    deposit.status = 'confirmed';
    deposit.confirmedAt = DateTime.now();
    deposit.confirmedBy = _currentUser.displayName;
    deposit.directorNotes = directorNotes;
    notifyListeners();
    return true;
  }

  Future<bool> flagBankDepositDiscrepancy(
      String depositId, String discrepancyNotes) async {
    if (_currentUser.role != UserRole.director ||
        !_currentUser.isActive ||
        discrepancyNotes.trim().isEmpty) return false;
    final index = _deposits.indexWhere((d) => d.id == depositId);
    if (index < 0) return false;
    final ok = await SupabaseRepository.instance.flagBankDepositDiscrepancy(
        depositId: depositId,
        directorId: _currentUser.id,
        discrepancyNotes: discrepancyNotes.trim());
    if (!ok) return false;
    _deposits[index].status = 'discrepancy';
    _deposits[index].directorNotes = discrepancyNotes.trim();
    notifyListeners();
    return true;
  }

  /// Cash count calculations
  void updateCashCount(int denomination, int count) {
    if (_cashCounts.containsKey(denomination)) {
      if (count < 0) throw ArgumentError('Note counts cannot be negative.');
      _cashCountDirty = true;
      _cashCounts[denomination] = count;
      notifyListeners();
    }
  }

  /// Persist the physical safe count to the daily_cash_counts audit table
  /// (§5.3). Returns 'saved' (written to Supabase), 'queued' (offline or
  /// write failed — handed to the Offline Engine) or 'failed'.
  Future<String> saveDailyCashAudit() async {
    if (!currentUser.canActAsCashier) {
      return 'failed';
    }
    final repo = SupabaseRepository.instance;
    final now = DateTime.now();
    if (repo.isConnected) {
      await refreshBranchCashOutflows();
      if (!_otherCashOutflowsLoaded ||
          _otherCashOutflowsDay != BusinessDay.key(now)) return 'failed';
    }
    final payload = <String, dynamic>{
      'station_id': _currentStationCode,
      // The audit is keyed by business date: keep the day it was counted even
      // when the write is queued and lands later.
      'business_date': BusinessDay.key(now),
      'cashier_id': _currentUser.id,
      'opening_cash': _openingCash,
      'cash_receipts': totalCashReceiptsForSafeReconciliation +
          totalInterimDropsForSafeReconciliation,
      'cash_expenses': totalPhysicalCashExpenses,
      'other_cash_outflows': otherCashOutflows,
      'handed_over_for_deposit': totalHandedOverDeposits,
      'expected_closing_cash': expectedClosingCash,
      'physical_total_counted': totalCountedCash,
      'count_1000': _cashCounts[1000] ?? 0,
      'count_500': _cashCounts[500] ?? 0,
      'count_200': _cashCounts[200] ?? 0,
      'count_100': _cashCounts[100] ?? 0,
      'count_50': _cashCounts[50] ?? 0,
      'count_20': _cashCounts[20] ?? 0,
      'count_10': _cashCounts[10] ?? 0,
      'deposit_status': 'awaiting_bank',
    };

    if (!repo.isConnected) {
      await _syncService.enqueue(
        actionType: SyncActionType.dailyCashAudit,
        payload: payload,
      );
      return 'queued';
    }

    final ok = await repo.recordDailyCashAuditPayload(payload);
    final businessDate = BusinessDay.key(now);
    _cashCountHistory.removeWhere(
      (r) => r['business_date']?.toString() == businessDate,
    );
    _cashCountHistory.insert(0, {
      ...payload,
      'recorded_at': now.toIso8601String(),
    });
    notifyListeners();
    if (ok) return 'saved';

    // Online write failed — keep the count safe in the queue for retry.
    await _syncService.enqueue(
      actionType: SyncActionType.dailyCashAudit,
      payload: payload,
    );
    return 'queued';
  }

  double get totalCountedCash {
    double sum = 0.0;
    _cashCounts.forEach((d, c) => sum += (d * c));
    return sum;
  }

  double get totalVerifiedCashReceipts {
    return _submissions
        .where((s) =>
            s.status == 'Verified' && _isCashDay(s.verifiedAt ?? s.submittedAt))
        .fold(
            0.0,
            (sum, s) =>
                sum +
                s.cashDeclared -
                _cashDrops
                    .where((d) =>
                        d.shiftId == s.shiftId &&
                        d.isAcknowledged &&
                        !_isCashDay(d.acknowledgedAt ?? d.createdAt))
                    .fold(0.0, (total, d) => total + d.amount));
  }

  double get totalCashReceiptsForSafeReconciliation =>
      totalVerifiedCashReceipts +
      _cashRepayments.values
          .where((r) => _isCashDay(DateTime.parse(r['created_at'] as String)))
          .fold(0.0, (total, r) => total + (r['amount'] as num).toDouble());

  double get totalPhysicalCashExpenses {
    return _expenses
        .where((e) =>
            (e.paymentSource == 'sales_cash' ||
                e.paymentSource == 'Cash Drawer') &&
            e.status != 'Rejected' &&
            _isCashDay(e.recordedAt))
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  /// All expenses awaiting Manager or Admin/Director approval
  List<BranchExpense> get pendingExpenses =>
      _expenses.where((e) => e.status == 'Pending Approval').toList();

  /// Total cash drawer expenses that are pending approval
  double get totalPendingCashExpenses {
    return pendingExpenses
        .where((e) =>
            e.paymentSource == 'sales_cash' || e.paymentSource == 'Cash Drawer')
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  double get totalHandedOverDeposits {
    return _deposits
        .where((d) => _isCashDay(d.handedOverAt))
        .fold(0.0, (sum, d) => sum + d.amount);
  }

  double get totalAcknowledgedInterimDrops {
    return _cashDrops
        .where((d) => d.isAcknowledged)
        .fold(0.0, (sum, d) => sum + d.amount);
  }

  /// Interim cash drops that have been acknowledged but whose shift is NOT yet verified
  double get totalUnverifiedInterimDrops {
    // Drops are linked to a shift, not to a submission, so the exclusion has to
    // be keyed on the submission's shift id. Using the submission id here never
    // matched anything, which double counted every acknowledged drop.
    final verifiedShiftIds = _submissions
        .where((s) =>
            s.status == 'Verified' && _isCashDay(s.verifiedAt ?? s.submittedAt))
        .map((s) => s.shiftId)
        .toSet();
    return _cashDrops
        .where((d) =>
            d.isAcknowledged &&
            _isCashDay(d.acknowledgedAt ?? d.createdAt) &&
            (d.shiftId == null || !verifiedShiftIds.contains(d.shiftId)))
        .fold(0.0, (sum, d) => sum + d.amount);
  }

  /// Canonical drop term of the physical safe-cash reconciliation.
  ///
  /// A verified shift declares its cash as `acknowledged drops + final
  /// handover`, so those notes are already inside [totalVerifiedCashReceipts].
  /// Adding them again would double count the same cash, which is why the
  /// reconciliation only counts drops from shifts that are not verified yet.
  ///
  /// Every screen, print-out and export that renders the safe-cash equation
  /// must use this value (never [totalAcknowledgedInterimDrops]) so the printed
  /// equation always adds up to [expectedClosingCash].
  double get totalInterimDropsForSafeReconciliation =>
      totalUnverifiedInterimDrops;

  double _otherCashOutflows = 0;
  String? _otherCashOutflowsDay;
  bool _otherCashOutflowsLoaded = false;
  double get otherCashOutflows =>
      _otherCashOutflowsDay == BusinessDay.key(DateTime.now())
          ? _otherCashOutflows
          : 0;

  Future<void> refreshBranchCashOutflows() async {
    final repo = SupabaseRepository.instance;
    if (!repo.isConnected ||
        !currentUser.isActive ||
        currentUser.role == UserRole.attendant) return;
    final actor = currentUser.id, station = currentStationId;
    final day = BusinessDay.key(DateTime.now());
    try {
      final result = await repo.client.rpc('app_branch_cash_outflows', params: {
        'p_station_id': station,
        'p_business_date': day,
      });
      if (actor != currentUser.id || station != currentStationId) return;
      _otherCashOutflows = (result as num).toDouble();
      _otherCashOutflowsDay = day;
      _otherCashOutflowsLoaded = true;
      notifyListeners();
    } catch (_) {
      if (actor == currentUser.id && station == currentStationId)
        _otherCashOutflowsLoaded = false;
    }
  }

  double get expectedClosingCash {
    return _openingCash +
        totalCashReceiptsForSafeReconciliation +
        totalInterimDropsForSafeReconciliation -
        totalPhysicalCashExpenses -
        totalHandedOverDeposits -
        otherCashOutflows;
  }

  double get cashDrawerVariance => totalCountedCash - expectedClosingCash;

  // ---------------------------------------------------------------------------
  // STATION SETUP CREATE FLOWS (§3.1, §4.8) — 'created' | 'queued' | 'failed'
  // ---------------------------------------------------------------------------

  /// Add a tank from Station Setup
  Future<String> createTank({
    required String code,
    required String productCode,
    required double capacityLitres,
    required double initialStockLitres,
  }) async {
    if (!_roleAllows({UserRole.director})) return 'failed';
    if (code.trim().isEmpty ||
        productCode.trim().isEmpty ||
        !capacityLitres.isFinite ||
        !initialStockLitres.isFinite ||
        capacityLitres <= 0 ||
        initialStockLitres > capacityLitres ||
        initialStockLitres < 0) {
      return 'failed';
    }

    final repo = SupabaseRepository.instance;
    final id = repo.generateUuid();
    final tank = LiveTankStock(
      code: code,
      product: productCode,
      capacity: capacityLitres,
      bookStock: initialStockLitres,
      physicalDip: initialStockLitres,
      lastDipTime: DateTime.now(),
    );

    if (repo.isConnected) {
      final ok = await repo.createTank(
        id: id,
        code: code,
        productCode: productCode,
        capacityLitres: capacityLitres,
        initialStockLitres: initialStockLitres,
        stationCode: _currentStationCode,
      );
      if (ok) {
        _tanks.add(tank);
        notifyListeners();
        return 'created';
      }
    }

    try {
      await _syncService.enqueue(
        actionType: SyncActionType.tankCreate,
        payload: {
          'id': id,
          'code': code,
          'name': '$productCode Tank $code',
          'capacity_litres': capacityLitres,
          'current_dip_litres': initialStockLitres,
          'calculated_stock_litres': initialStockLitres,
          'is_interlocked': false,
          'product_code': productCode,
          'station_code': _currentStationCode,
        },
      );
    } catch (_) {
      return 'failed';
    }

    _tanks.add(tank);
    notifyListeners();
    return 'queued';
  }

  /// Add a pump nozzle from Station Setup.
  /// 'created' = the server assigned the pump number, 'queued' = the record
  /// waits in the offline outbox, 'failed' = the action is not permitted.
  Future<String> createNozzle({
    required String displayName,
    required String productCode,
    required String tankCode,
    required double latestMeterReading,
    String? requestId,
  }) async {
    final repo = SupabaseRepository.instance;
    final owner = _syncService.captureOwner;
    if (!currentUser.isActive ||
        currentUser.role != UserRole.director ||
        repo.authUserId == null ||
        currentStationCode.isEmpty ||
        !latestMeterReading.isFinite ||
        latestMeterReading < 0) return 'failed';
    String name;
    try {
      name = NozzleItem.validateName(displayName);
    } on FormatException {
      return 'failed';
    }
    final id = requestId ?? repo.generateUuid();

    if (repo.isConnected) {
      final row = await repo.createNozzle(
          id: id,
          displayName: name,
          productCode: productCode,
          tankCode: tankCode,
          latestMeterReading: latestMeterReading,
          stationCode: currentStationCode);
      if (!_syncService.isCurrentOwner(owner)) return 'failed';
      if (row != null && row['id'] == id) {
        final point = NozzleItem(
            id: id,
            displayName: row['display_name'] as String,
            nozzleNumber: (row['nozzle_number'] as num).toInt(),
            productName: productCode,
            tankCode: tankCode,
            openingReading: (row['latest_meter_reading'] as num).toDouble(),
            pricePerLitre: productCode == 'PMS' ? _pmsPrice : _agoPrice);
        _nozzles.removeWhere((n) => n.id == id);
        _nozzles.add(point);
        notifyListeners();
        return 'created';
      }
      // The server refused the pump. Keep the record in the outbox instead of
      // dropping it; the operator sees it on the sync bar if it keeps failing.
    }

    try {
      await _syncService.enqueue(
        actionType: SyncActionType.nozzleCreate,
        payload: {
          'id': id,
          'display_name': name,
          'product_code': productCode,
          'tank_code': tankCode,
          'latest_meter_reading': latestMeterReading,
          'station_code': currentStationCode,
        },
      );
    } catch (_) {
      return 'failed';
    }

    _nozzles.removeWhere((n) => n.id == id);
    _nozzles.add(NozzleItem(
      id: id,
      displayName: name,
      nozzleNumber: 0,
      productName: productCode,
      tankCode: tankCode,
      openingReading: latestMeterReading,
      pricePerLitre: productCode == 'PMS' ? _pmsPrice : _agoPrice,
      isPendingSync: true,
    ));
    notifyListeners();
    return 'queued';
  }

  Future<bool> renamePump(String id, String name) async {
    if (!currentUser.isActive || currentUser.role != UserRole.director)
      return false;
    final owner = _syncService.captureOwner;
    final label = await SupabaseRepository.instance
        .renameNozzle(id, currentStationCode, name);
    if (label == null || !_syncService.isCurrentOwner(owner)) return false;
    final index = _nozzles.indexWhere((n) => n.id == id);
    if (index < 0) return false;
    final old = _nozzles[index];
    _nozzles[index] = NozzleItem(
        id: old.id,
        displayName: label,
        nozzleNumber: old.nozzleNumber,
        productName: old.productName,
        tankCode: old.tankCode,
        openingReading: old.openingReading,
        closingReading: old.closingReading,
        pricePerLitre: old.pricePerLitre,
        carriedLitres: old.carriedLitres,
        carriedSalesValue: old.carriedSalesValue,
        isOpeningConfirmed: old.isOpeningConfirmed);
    notifyListeners();
    return true;
  }

  String pumpLabel(int number) =>
      nozzles.where((n) => n.nozzleNumber == number).firstOrNull?.label ??
      'Pump$number';

  /// Onboard a credit customer from Station Setup
  /// A director decides per customer whether each credit sale needs a photo of
  /// the signed requisition slip. Needs a live connection: the server checks
  /// the director role and enforces the rule on every credit sale.
  Future<bool> setRequisitionSlipRequirement(
      String customerId, bool required) async {
    if (!_currentUser.isActive || _currentUser.role != UserRole.director) {
      return false;
    }
    final idx = _creditCustomers.indexWhere((c) => c.id == customerId);
    if (idx < 0) return false;
    final ok = await SupabaseRepository.instance
        .setRequisitionSlipRequirement(customerId, required);
    if (!ok) return false;
    _creditCustomers[idx] =
        _creditCustomers[idx].copyWith(requiresRequisitionSlip: required);
    notifyListeners();
    return true;
  }

  Future<String> createCreditCustomer({
    required String companyName,
    required String contactPerson,
    required int paymentTermsDays,
    double creditLimit = 0,
    bool requiresRequisitionSlip = true,
  }) async {
    if (!_currentUser.isActive || _currentUser.role != UserRole.director)
      return 'failed';
    if (companyName.trim().isEmpty ||
        paymentTermsDays <= 0 ||
        !creditLimit.isFinite ||
        creditLimit < 0) return 'failed';

    final repo = SupabaseRepository.instance;
    final id = repo.generateUuid();
    final customer = CreditCustomer(
      id: id,
      name: companyName,
      outstanding: 0,
      lastRepayment: 'No repayment yet',
      dueDate: '$paymentTermsDays days',
      status: CustomerCreditStatus.current,
      requiresRequisitionSlip: requiresRequisitionSlip,
    );

    if (repo.isConnected) {
      final ok = await repo.createCreditCustomer(
        id: id,
        companyName: companyName,
        contactPerson: contactPerson,
        paymentTermsDays: paymentTermsDays,
        stationCode: _currentStationCode,
        creditLimit: creditLimit,
        requiresRequisitionSlip: requiresRequisitionSlip,
      );
      if (ok) {
        _creditCustomers.add(customer);
        notifyListeners();
        return 'created';
      }
    }

    try {
      await _syncService.enqueue(
        actionType: SyncActionType.creditCustomerCreate,
        payload: {
          'id': id,
          'company_name': companyName,
          'contact_person': contactPerson,
          'payment_terms_days': paymentTermsDays,
          'credit_limit': creditLimit,
          'outstanding_balance': 0,
          'status': 'current',
          'requires_requisition_slip': requiresRequisitionSlip,
          'station_code': _currentStationCode,
        },
      );
    } catch (_) {
      return 'failed';
    }

    _creditCustomers.add(customer);
    notifyListeners();
    return 'queued';
  }

  // ---------------------------------------------------------------------------
  // INTERLOCKED TANK CHANGEOVERS & FORECOURT SETUP (§3.1, §7)
  // ---------------------------------------------------------------------------

  /// Branch Manager & Director: Execute manifold changeover (§3.1, §7)
  Future<bool> executeTankChangeover({
    required String requestId,
    required String productCode,
    required String fromTankCode,
    required String toTankCode,
    required Map<String, double> switchReadings,
    double? fromTankDip,
    double? toTankDip,
    String? notes,
  }) async {
    if (!_roleAllows({UserRole.manager, UserRole.director})) return false;
    final repo = SupabaseRepository.instance;
    final owner = _syncService.captureOwner;
    final success = await repo.recordTankChangeover(
      requestId: requestId,
      stationCode: _currentStationCode,
      productCode: productCode,
      fromTankCode: fromTankCode,
      toTankCode: toTankCode,
      switchReadings: switchReadings,
      fromTankDip: fromTankDip,
      toTankDip: toTankDip,
      notes: notes,
      switchedBy: _currentUser.id,
    );

    if (!success || !_syncService.isCurrentOwner(owner)) return false;
    // Update local equipment by permanent UUID, never by a parsed display name.
    for (final nozzleStr in switchReadings.keys) {
      if (nozzleStr.isNotEmpty) {
        final idx = _nozzles.indexWhere((n) => n.id == nozzleStr);
        if (idx != -1) {
          _nozzles[idx] = _nozzles[idx].withSupplyingTank(toTankCode);
        }
      }
    }

    _saveShiftWorkspace();
    // Update the supplying tank without changing other connection groups.
    for (final t in _tanks) {
      if (t.code == fromTankCode) t.isActiveSupply = false;
      if (t.code == toTankCode) t.isActiveSupply = true;
      if (t.code == fromTankCode && fromTankDip != null)
        t.physicalDip = fromTankDip;
      if (t.code == toTankCode && toTankDip != null) t.physicalDip = toTankDip;
    }

    _notifService.postNotification(
      title: 'Manifold Changeover Applied',
      message:
          'Switched from $fromTankCode to $toTankCode for $productCode at $_currentStationName.',
      type: NotificationType.info,
      targetRole: UserRole.manager,
      actionRouteName: '17 Manager Dashboard',
    );

    notifyListeners();
    return success;
  }

  Future<bool> releaseTankConnection(String product, String group) async {
    if (!_roleAllows({UserRole.manager, UserRole.director})) return false;
    final owner = _syncService.captureOwner;
    final saved = await SupabaseRepository.instance.configureTankConnection({
      'station_code': currentStationCode,
      'product_code': product,
      'group_name': group,
      'release': true,
    });
    if (!saved || !_syncService.isCurrentOwner(owner)) return false;
    await syncWithSupabase();
    return _syncService.isCurrentOwner(owner);
  }

  Future<bool> configureTankConnection(
      {required String product,
      required String name,
      required List<String> tankCodes,
      required List<String> nozzleIds,
      required String activeTank}) async {
    if (!_roleAllows({UserRole.manager, UserRole.director})) return false;
    final owner = _syncService.captureOwner;
    final saved = await SupabaseRepository.instance.configureTankConnection({
      'station_code': currentStationCode,
      'product_code': product,
      'group_name': name.trim(),
      'tank_codes': tankCodes,
      'nozzle_ids': nozzleIds,
      'active_tank_code': activeTank,
    });
    if (!saved || !_syncService.isCurrentOwner(owner)) return false;
    await syncWithSupabase();
    return _syncService.isCurrentOwner(owner);
  }

  /// Director / Admin: Update station interlock capability
  Future<bool> updateStationInterlockConfig(bool hasInterlockedTanks) async {
    if (!_roleAllows({UserRole.director})) return false;
    final repo = SupabaseRepository.instance;
    final owner = _syncService.captureOwner;
    final saved = await repo.updateStationInterlockStatus(
        _currentStationCode, hasInterlockedTanks);
    if (!saved || !_syncService.isCurrentOwner(owner)) return false;
    _hasInterlockedTanks = hasInterlockedTanks;
    notifyListeners();
    return true;
  }

  /// Director / Admin: Update tank interlock twin flag
  Future<bool> updateTankInterlockConfig(
      String tankCode, bool isInterlocked) async {
    if (!_roleAllows({UserRole.director})) return false;
    final repo = SupabaseRepository.instance;
    final tank = _tanks.where((t) => t.code == tankCode).firstOrNull;
    if (tank == null) return false;
    final owner = _syncService.captureOwner;
    final saved = await repo.updateTankInterlock(
        _currentStationCode, tankCode, isInterlocked);
    if (!saved || !_syncService.isCurrentOwner(owner)) return false;
    tank.isInterlocked = isInterlocked;
    notifyListeners();
    return true;
  }

  /// Director / Admin: Remap nozzle to supplying tank
  Future<bool> assignNozzleSupplyingTank(
      int nozzleNumber, String targetTankCode) async {
    if (!currentUser.isActive || currentUser.role != UserRole.director)
      return false;
    final index = _nozzles.indexWhere((n) => n.nozzleNumber == nozzleNumber);
    if (index < 0 || _nozzles[index].id.isEmpty) return false;
    final old = _nozzles[index];
    final owner = _syncService.captureOwner;
    final saved = await SupabaseRepository.instance
        .updateNozzleSupplyingTank(old.id, targetTankCode, currentStationCode);
    if (!saved || !_syncService.isCurrentOwner(owner)) return false;
    _nozzles[index] = NozzleItem(
        id: old.id,
        displayName: old.displayName,
        nozzleNumber: old.nozzleNumber,
        productName: old.productName,
        tankCode: targetTankCode,
        openingReading: old.openingReading,
        closingReading: old.closingReading,
        pricePerLitre: old.pricePerLitre,
        carriedLitres: old.carriedLitres,
        carriedSalesValue: old.carriedSalesValue,
        isOpeningConfirmed: old.isOpeningConfirmed);
    final activeCodes = _nozzles.map((n) => n.tankCode).toSet();
    for (final t in _tanks) {
      t.isActiveSupply = activeCodes.contains(t.code);
    }
    notifyListeners();
    return true;
  }

  /// Switch the active station context (e.g., when Director navigates between stations)
  void switchStation(Station station, {bool refresh = true}) {
    if (station.code == _currentStationCode) return;
    _saveShiftWorkspace();
    _currentStationId = station.id;
    _syncService.bindOwner(
        profileId: _currentUser.id,
        authUserId: SupabaseRepository.instance.authUserId,
        stationId: station.id);
    _pmsPrice = 0;
    _agoPrice = 0;
    _nozzles.clear();
    _tanks.clear();
    _creditCustomers.clear();
    _submissions.clear();
    _expenses.clear();
    _deliveries.clear();
    _tankDipHistory.clear();
    _cashCountHistory.clear();
    _salaryAdjustments.clear();
    _payrollSettlements.clear();
    _otherCashOutflows = 0;
    _otherCashOutflowsDay = null;
    _otherCashOutflowsLoaded = false;
    _deposits.clear();
    _cashDrops.clear();
    _cashSubmissionsLoadError = null;
    _posTransactions.clear();
    _creditSalesRecords.clear();
    _shiftAdjustments.clear();
    _openingCash = 0;
    _cashCountDirty = false;
    _cashRepayments.clear();
    _cashCounts.updateAll((key, value) => 0);
    _currentShiftId = null;
    _shiftSessionRowCreated = false;
    _sessionShiftType = null;
    resetShiftProgress();
    _currentStationCode = station.code;
    _currentStationName = station.name;
    _hasInterlockedTanks = station.hasInterlockedTanks;
    // Prove the active branch to the database on every request.
    SupabaseRepository.instance
        .setRequestStation(code: station.code, id: station.id);
    notifyListeners();
    if (refresh) syncWithSupabase();
  }

  /// Director / Admin: Register and onboard a new branch station (§1)
  Future<Station?> registerNewStation({
    required String code,
    required String name,
    String? address,
    String? phone,
    String? managerName,
    bool hasInterlockedTanks = false,
  }) async {
    final repo = SupabaseRepository.instance;
    final profileId = currentUser.id;
    final authId = repo.authUserId;
    if (!currentUser.isActive ||
        currentUser.role != UserRole.director ||
        authId == null) return null;
    final st = await repo.createStation(
      code: code,
      name: name,
      address: address,
      phone: phone,
      managerName: managerName,
      hasInterlockedTanks: hasInterlockedTanks,
    );
    if (authId != repo.authUserId ||
        currentUser.id != profileId ||
        !currentUser.isActive) return null;
    if (st != null) {
      _stations.removeWhere((s) => s.id == st.id || s.code == st.code);
      _stations.add(st);
      notifyListeners();
    }
    return st;
  }

  // ---------------------------------------------------------------------------
  // STAFF & ATTENDANT MANAGEMENT (§2.1–§2.4, §4.7)
  // ---------------------------------------------------------------------------

  /// Onboard a new pump attendant, cashier, or manager (§2.2).
  /// Captures: Full name, display name, role, station, phone, address, and shortee/surety info.
  /// Enforces: Base salary can only be configured if currentUser is Director.
  Future<UserProfile?> onboardStaff({
    required String fullName,
    required String displayName,
    required UserRole role,
    required String pin,
    required String stationCode,
    String? phone,
    String? address,
    String? suretyName,
    String? suretyPhone,
    String? suretyAddress,
    double baseSalary = 0.0,
    bool cashierEnabled = false,
  }) async {
    if (!_roleAllows({UserRole.manager, UserRole.director})) return null;
    if (cashierEnabled &&
        (currentUser.role != UserRole.director || role != UserRole.manager))
      return null;
    final actualSalary =
        currentUser.role == UserRole.director ? baseSalary : 0.0;
    final repo = SupabaseRepository.instance;

    // Offline: keep the onboarding in the outbox so the staff row is created
    // on the server once connectivity returns. The PIN is hashed before it is
    // queued, so no plaintext credential is written to the device.
    if (!repo.isConnected) {
      final id = repo.generateUuid();
      final profile = UserProfile(
        id: id,
        displayName: displayName,
        fullName: fullName,
        role: role,
        stationName: stationCode,
        phone: phone,
        address: address,
        suretyName: suretyName,
        suretyPhone: suretyPhone,
        suretyAddress: suretyAddress,
        baseSalary: actualSalary,
        isActive: true,
        isPendingSync: true,
        cashierEnabled: cashierEnabled,
      );
      try {
        await _syncService.enqueue(
          actionType: SyncActionType.staffCreate,
          payload: {
            'id': id,
            'full_name': fullName,
            'display_name': displayName,
            'role': role.name,
            'pin_hash': SupabaseRepository.hashPin(pin),
            'phone': phone,
            'address': address,
            'surety_name': suretyName,
            'surety_phone': suretyPhone,
            'surety_address': suretyAddress,
            'base_salary': actualSalary,
            'is_active': true,
            'cashier_enabled': cashierEnabled,
            'station_code': stationCode,
          },
        );
      } catch (_) {
        return null;
      }
      _staff.removeWhere((s) => s.id == id);
      _staff.add(profile);
      notifyListeners();
      return profile;
    }

    final newProfile = await repo.createStaffProfile(
      fullName: fullName,
      displayName: displayName,
      role: role,
      pin: pin,
      stationCode: stationCode,
      phone: phone,
      address: address,
      suretyName: suretyName,
      suretyPhone: suretyPhone,
      suretyAddress: suretyAddress,
      baseSalary: actualSalary,
      cashierEnabled: cashierEnabled,
    );

    if (newProfile != null) {
      _staff.removeWhere((s) => s.id == newProfile.id);
      _staff.add(newProfile);
      notifyListeners();
    }
    return newProfile;
  }

  /// Update staff monthly base salary (Director-only restriction enforced here & backend)
  Future<bool> updateStaffSalary({
    required String profileId,
    required double baseSalary,
  }) async {
    if (currentUser.role != UserRole.director) {
      return false; // Strictly restricted
    }
    final repo = SupabaseRepository.instance;
    final ok = await repo.updateStaffSalary(
        profileId: profileId, baseSalary: baseSalary);
    if (ok) {
      final idx = _staff.indexWhere((s) => s.id == profileId);
      if (idx != -1) {
        final old = _staff[idx];
        _staff[idx] = UserProfile(
          id: old.id,
          displayName: old.displayName,
          fullName: old.fullName,
          role: old.role,
          cashierEnabled: old.cashierEnabled,
          stationName: old.stationName,
          stationId: old.stationId,
          phone: old.phone,
          address: old.address,
          suretyName: old.suretyName,
          suretyPhone: old.suretyPhone,
          suretyAddress: old.suretyAddress,
          baseSalary: baseSalary,
          isActive: old.isActive,
        );
        notifyListeners();
      }
    }
    return ok;
  }

  /// Reset attendant login PIN (§2.3)
  Future<bool> resetStaffPin({
    required String profileId,
    required String newPin,
  }) async {
    if (!_roleAllows({UserRole.director})) return false;
    final repo = SupabaseRepository.instance;
    return await repo.resetStaffPin(profileId: profileId, newPin: newPin);
  }

  /// Toggle active / inactive status (Deactivate or Reactivate)
  Future<bool> toggleStaffStatus({
    required String profileId,
    required bool isActive,
  }) async {
    if (!_roleAllows({UserRole.director})) return false;
    final repo = SupabaseRepository.instance;
    final ok =
        await repo.toggleStaffStatus(profileId: profileId, isActive: isActive);
    if (ok) {
      final idx = _staff.indexWhere((s) => s.id == profileId);
      if (idx != -1) {
        final old = _staff[idx];
        _staff[idx] = UserProfile(
          id: old.id,
          displayName: old.displayName,
          fullName: old.fullName,
          role: old.role,
          cashierEnabled: old.cashierEnabled,
          stationName: old.stationName,
          stationId: old.stationId,
          phone: old.phone,
          address: old.address,
          suretyName: old.suretyName,
          suretyPhone: old.suretyPhone,
          suretyAddress: old.suretyAddress,
          baseSalary: old.baseSalary,
          isActive: isActive,
        );
        notifyListeners();
      }
    }
    return ok;
  }

  // ---------------------------------------------------------------------------
  // INTRA-SHIFT CASH DROPS & POS TRANSACTIONS (§2.6, §4.1, §4.4)
  // ---------------------------------------------------------------------------

  /// Attendant submits an interim cash drop to Cashier (§2.6)
  Future<InterimCashDrop?> recordInterimCashDrop({
    required double amount,
    String? notes,
  }) async {
    if (!_roleAllows({UserRole.attendant}) || !hasAssignedShift) return null;
    final repo = SupabaseRepository.instance;
    final drop = await repo.createInterimCashDrop(
      stationCode: _currentStationCode,
      attendantId: _currentUser.id,
      attendantName: _currentUser.fullName,
      amount: amount,
      notes: notes,
      shiftId: currentShiftId,
      pumpNames: _nozzles.map((p) => '${p.label} · ${p.productName}').toList(),
    );

    if (drop != null) {
      _cashDrops.removeWhere((d) => d.id == drop.id);
      _cashDrops.insert(0, drop);

      // Offline: queue the drop for interim_cash_drops instead of the
      // memory-only fallback (a mis-typed branchExpense enqueue here
      // previously poisoned the queue).
      if (!repo.isConnected) {
        _syncService.enqueue(
          actionType: SyncActionType.interimCashDrop,
          payload: drop.toJson(),
        );
      }

      // Post high-priority notification to Cashier
      _notifService.postNotification(
        title: 'Incoming Interim Cash Drop',
        message:
            '${_currentUser.displayName} submitted ${CurrencyFormatter.formatNaira(amount)} cash drop for acknowledgement.',
        type: NotificationType.warning,
        targetRole: UserRole.cashier,
        actionRouteName: '16 Cashier Verification',
      );

      notifyListeners();
    }
    return drop;
  }

  /// Cashier acknowledges receipt of interim cash drop (§4.1, §4.4)
  Future<bool> acknowledgeCashDrop(String dropId,
      {double? countedAmount}) async {
    if (countedAmount == null) return false;
    final drop = _cashDrops.where((d) => d.id == dropId).firstOrNull;
    return drop != null && await reviewCashSubmission(drop, countedAmount, '');
  }

  Future<bool> reviewCashSubmission(
      InterimCashDrop drop, double counted, String note) async {
    if (!currentUser.canActAsCashier) return false;
    final owner = _syncService.captureOwner;
    final ok = await SupabaseRepository.instance
        .reviewCashSubmission(drop, counted, note);
    if (!_syncService.isCurrentOwner(owner)) return false;
    await syncWithSupabase();
    return ok;
  }

  Future<bool> correctCashSubmission(
      InterimCashDrop drop, double amount, String reason) async {
    if (currentUser.role != UserRole.attendant ||
        currentUser.id != drop.attendantId) return false;
    final owner = _syncService.captureOwner;
    final ok = await SupabaseRepository.instance
        .correctCashSubmission(drop, amount, reason);
    if (!_syncService.isCurrentOwner(owner)) return false;
    await syncWithSupabase();
    return ok;
  }

  /// Attendant logs in-between POS card or bank transfer payment (§4.4)
  Future<PosTransaction?> recordPosTransaction({
    required String paymentChannel,
    required double amount,
    String? terminalName,
    String? referenceNumber,
    String? storagePath,
    String? customerVehicle,
  }) async {
    if (!_roleAllows({UserRole.attendant}) || !hasAssignedShift) return null;
    final repo = SupabaseRepository.instance;
    final tx = await repo.recordShiftPosTransaction(
      stationCode: _currentStationCode,
      attendantId: _currentUser.id,
      attendantName: _currentUser.displayName,
      paymentChannel: paymentChannel,
      amount: amount,
      terminalName: terminalName,
      referenceNumber: referenceNumber,
      storagePath: storagePath,
      customerVehicle: customerVehicle,
      shiftId: currentShiftId,
    );

    if (tx != null) {
      _posTransactions.removeWhere((p) => p.id == tx.id);
      _posTransactions.insert(0, tx);

      // Offline: queue for shift_pos_transactions (previously a bogus
      // evidencePhoto enqueue dispatched to the photo uploader and always
      // failed).
      if (!repo.isConnected) {
        _syncService.enqueue(
          actionType: SyncActionType.posTransaction,
          payload: tx.toJson(),
        );
      }

      notifyListeners();
    }
    return tx;
  }
}
