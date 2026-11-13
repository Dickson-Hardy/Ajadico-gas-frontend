import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/supabase_repository.dart';
import 'sync_queue_item.dart';

class QueueOwner {
  const QueueOwner(
      this.profileId, this.authUserId, this.stationId, this.generation);
  final String? profileId;
  final String? authUserId;
  final String? stationId;
  final int generation;
}

/// Connection and sync status indicator data
class SyncStatusInfo {
  final bool isOnline;
  final bool isSyncing;
  final int pendingCount;
  final int failedCount;
  final int deadCount;
  final DateTime? lastSyncedAt;
  final String? activeItemTitle;

  const SyncStatusInfo({
    required this.isOnline,
    required this.isSyncing,
    required this.pendingCount,
    required this.failedCount,
    this.deadCount = 0,
    this.lastSyncedAt,
    this.activeItemTitle,
  });

  bool get isAllSynced =>
      pendingCount == 0 && failedCount == 0 && deadCount == 0;
}

/// Offline-First Forecourt Sync Engine (BRD §2, §4, §5)
/// Handles intermittent cellular/power connectivity on pump island tablets,
/// guarantees idempotent outbox queuing, and executes FIFO synchronization.
class OfflineSyncService extends ChangeNotifier {
  static final OfflineSyncService instance = OfflineSyncService._internal();
  OfflineSyncService._internal() : _repository = SupabaseRepository.instance {
    _isOnline = _repository.isConnected;
    _startPeriodicConnectivityCheck();
    _ready = _initPrefs();
  }

  @visibleForTesting
  OfflineSyncService.forTesting(
      {required SupabaseRepository repository,
      Future<bool> Function(String)? persist,
      required Future<bool> Function(SyncQueueItem, SupabaseRepository)
          dispatch})
      : _repository = repository,
        _testDispatch = dispatch {
    if (kReleaseMode) throw StateError('Test sync services are disabled');
    _ready = _initPrefs();
    _testPersist = persist;
  }
  final SupabaseRepository _repository;
  Future<bool> Function(SyncQueueItem, SupabaseRepository)? _testDispatch;
  Future<bool> Function(String)? _testPersist;

  static const String _prefsKey = 'offline_sync_queue';
  SharedPreferences? _prefs;
  late final Future<void> _ready;
  Future<void> _lastWrite = Future<void>.value();

  /// Consecutive server rejections tolerated before a record is parked for
  /// manual review instead of being retried forever.
  static const int maxServerRejections = 5;

  /// Exponential backoff: 15s, 30s, 60s, 120s ... capped at 15 minutes.
  static const Duration maxRetryBackoff = Duration(minutes: 15);

  /// First retry delay; it doubles with every further attempt.
  @visibleForTesting
  static Duration retryBackoffBase = const Duration(seconds: 15);

  static Duration backoffFor(int attempt) {
    final exponent = attempt < 1 ? 1 : (attempt > 16 ? 16 : attempt);
    final seconds = retryBackoffBase.inSeconds * (1 << (exponent - 1));
    return Duration(
        seconds: seconds > maxRetryBackoff.inSeconds
            ? maxRetryBackoff.inSeconds
            : seconds);
  }

  Future<void> _initPrefs() async {
    _prefs = await SharedPreferences.getInstance();
    _loadFromDisk();
  }

  void _loadFromDisk() {
    if (_prefs == null) return;
    final jsonString = _prefs!.getString(_prefsKey);
    if (jsonString != null) {
      try {
        final List<dynamic> decoded = json.decode(jsonString);
        final diskItems = decoded
            .map((e) =>
                SyncQueueItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        for (final item in diskItems) {
          if (item.status == SyncItemStatus.syncing)
            item.status = SyncItemStatus.pending;
        }
        // Preserve any in-memory items enqueued before async prefs resolution
        for (final item in _queue) {
          if (!diskItems.any((d) => d.id == item.id)) {
            diskItems.add(item);
          }
        }
        _queue.clear();
        _queue.addAll(diskItems);
        notifyListeners();
      } catch (e) {
        debugPrint('Error loading sync queue: $e');
        rethrow;
      }
    }
  }

  Future<void> _saveToDisk() {
    final jsonString = json.encode(_queue.map((e) => e.toJson()).toList());
    final write = _lastWrite.catchError((Object _) {}).then((_) async {
      await _ready;
      if (!await (_testPersist?.call(jsonString) ??
          _prefs!.setString(_prefsKey, jsonString))) {
        throw StateError('Could not save the offline queue. Please retry.');
      }
    });
    _lastWrite = write;
    return write;
  }

  final List<SyncQueueItem> _queue = [];
  bool _isOnline = false;
  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  String? _activeItemTitle;
  Timer? _heartbeatTimer;
  bool _probing = false;
  String? _ownerProfileId;
  String? _ownerAuthUserId;
  String? _ownerStationId;
  int _sessionGeneration = 0;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  QueueOwner get captureOwner => QueueOwner(
      _ownerProfileId, _ownerAuthUserId, _ownerStationId, _sessionGeneration);
  bool isCurrentOwner(QueueOwner owner) =>
      owner.generation == _sessionGeneration &&
      owner.profileId == _ownerProfileId &&
      owner.authUserId == _ownerAuthUserId &&
      owner.stationId == _ownerStationId;

  void bindOwner({String? profileId, String? authUserId, String? stationId}) {
    _sessionGeneration++;
    _ownerProfileId = profileId;
    _ownerAuthUserId = authUserId;
    _ownerStationId = stationId;
    if (_isOnline && !_isSyncing) unawaited(triggerSync());
  }

  bool _mayReplay(SyncQueueItem item) =>
      _repository.authUserId == _ownerAuthUserId &&
      item.belongsTo(_ownerProfileId, _ownerAuthUserId, _ownerStationId);

  int get heldCount => _queue.where((item) => !_mayReplay(item)).length;

  List<SyncQueueItem> get queue => List.unmodifiable(_queue);
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  int get pendingCount =>
      _queue.where((e) => e.status == SyncItemStatus.pending).length;
  int get failedCount =>
      _queue.where((e) => e.status == SyncItemStatus.failed).length;
  int get deadCount =>
      _queue.where((e) => e.status == SyncItemStatus.dead).length;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  SyncStatusInfo get statusInfo => SyncStatusInfo(
        isOnline: _isOnline,
        isSyncing: _isSyncing,
        pendingCount: pendingCount,
        failedCount: failedCount,
        deadCount: deadCount,
        lastSyncedAt: _lastSyncedAt,
        activeItemTitle: _activeItemTitle,
      );

  /// Test-only control; production connectivity comes from the repository.
  @visibleForTesting
  void setConnectivityForTesting(bool online) {
    if (kReleaseMode)
      throw StateError('Test connectivity controls are disabled');
    _isOnline = online;
    notifyListeners();
    if (_isOnline && pendingCount > 0) {
      triggerSync();
    }
  }

  /// Generate a unique idempotent transaction key
  String generateIdempotencyKey(String prefix) {
    final rand = Random().nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    final ts = DateTime.now().millisecondsSinceEpoch;
    return '$prefix-$ts-$rand';
  }

  /// Enqueue an action to the persistent outbox queue
  Future<SyncQueueItem> enqueue({
    required SyncActionType actionType,
    required Map<String, dynamic> payload,
    String? explicitId,
    QueueOwner? owner,
  }) async {
    if (_disposed) throw StateError('The sync service has been closed');
    final originatingOwner = owner ?? captureOwner;
    final item = SyncQueueItem(
      id: explicitId ??
          generateIdempotencyKey(actionType.name.substring(0, 3).toUpperCase()),
      actionType: actionType,
      payload:
          Map<String, dynamic>.from(json.decode(json.encode(payload)) as Map),
      createdAt: DateTime.now(),
      ownerProfileId: originatingOwner.profileId,
      ownerAuthUserId: originatingOwner.authUserId,
      ownerStationId: originatingOwner.stationId,
      status: SyncItemStatus.pending,
    );

    _queue.add(item);
    try {
      await _ready;
      await _saveToDisk();
    } catch (_) {
      _queue.remove(item);
      rethrow;
    }
    notifyListeners();

    // If online, immediately attempt synchronization
    if (_isOnline && !_isSyncing) {
      unawaited(triggerSync());
    }

    return item;
  }

  /// Trigger synchronization of all pending items in FIFO order
  Future<void> discardEvidence(
      {required String bucket,
      required String path,
      required QueueOwner owner}) async {
    if (_disposed) throw StateError('The sync service has been closed');
    await _ready;
    final removed = <({int index, SyncQueueItem item})>[];
    for (var index = 0; index < _queue.length; index++) {
      final item = _queue[index];
      if (item.belongsTo(owner.profileId, owner.authUserId, owner.stationId) &&
          (item.actionType == SyncActionType.evidencePhotoUpload ||
              item.actionType == SyncActionType.evidencePhoto) &&
          item.payload['bucket'] == bucket &&
          item.payload['path'] == path &&
          item.status != SyncItemStatus.syncing) {
        removed.add((index: index, item: item));
      }
    }
    final cleanup = SyncQueueItem(
        id: generateIdempotencyKey('DEL'),
        actionType: SyncActionType.evidencePhotoDelete,
        payload: {'bucket': bucket, 'path': path},
        createdAt: DateTime.now(),
        ownerProfileId: owner.profileId,
        ownerAuthUserId: owner.authUserId,
        ownerStationId: owner.stationId);
    // Cancellation and cleanup are one persisted edit. On failure, preserve
    // the selected photo's original upload and leave no deletion behind.
    for (final entry in removed) {
      _queue.remove(entry.item);
    }
    _queue.add(cleanup);
    try {
      await _saveToDisk();
    } catch (_) {
      _queue.remove(cleanup);
      for (final entry in removed) {
        if (!_queue.contains(entry.item)) {
          _queue.insert(min(entry.index, _queue.length), entry.item);
        }
      }
      rethrow;
    }
    notifyListeners();
    if (_isOnline && !_isSyncing) unawaited(triggerSync());
  }

  /// Trigger synchronization of all pending items in FIFO order
  Future<void> triggerSync() async {
    if (_disposed || _isSyncing || !_isOnline) return;
    _isSyncing = true;
    try {
      await _ready;
    } catch (_) {
      _isSyncing = false;
      rethrow;
    }

    final now = DateTime.now();
    final pendingItems = _queue
        .where((e) => e.status != SyncItemStatus.completed)
        .where(_mayReplay)
        .toList();

    if (pendingItems.isEmpty) {
      _isSyncing = false;
      return;
    }

    _isSyncing = true;
    notifyListeners();

    final generation = _sessionGeneration;
    final repo = _repository.snapshotForAuthenticatedSession();
    if (repo == null) {
      _isSyncing = false;
      notifyListeners();
      return;
    }

    try {
      for (final item in pendingItems) {
        if (!_queue.contains(item)) continue;
        if (item.status == SyncItemStatus.dead ||
            (item.nextAttemptAt?.isAfter(now) ?? false)) break;
        if (!_isOnline || generation != _sessionGeneration || !_mayReplay(item))
          break;

        item.status = SyncItemStatus.syncing;
        item.lastAttemptedAt = DateTime.now();
        _activeItemTitle = item.humanTitle;
        notifyListeners();

        try {
          final success = await (_testDispatch?.call(item, repo) ??
              _dispatchItem(item, repo));

          if (success) {
            item.status = SyncItemStatus.completed;
            item.lastError = null;
            item.rejectionCount = 0;
            item.nextAttemptAt = null;
            _lastSyncedAt = DateTime.now();
            // Remove completed item from active queue
            _queue.remove(item);
          } else {
            // The server refused the transaction: count it towards the
            // dead-letter budget and back off before the next attempt.
            item.retryCount += 1;
            item.rejectionCount += 1;
            if (item.rejectionCount >= maxServerRejections) {
              item.status = SyncItemStatus.dead;
              item.nextAttemptAt = null;
              item.lastError =
                  'Rejected by the server ${item.rejectionCount} times. Automatic sync stopped for this record.';
            } else {
              item.status = SyncItemStatus.failed;
              item.nextAttemptAt =
                  DateTime.now().add(backoffFor(item.rejectionCount));
              item.lastError = 'Remote persistence rejected transaction';
            }
          }
        } catch (e) {
          final errStr = e.toString().toLowerCase();
          final isNetworkError = errStr.contains('socket') ||
              errStr.contains('connection') ||
              errStr.contains('network') ||
              errStr.contains('clientexception') ||
              errStr.contains('failed host lookup');

          if (isNetworkError) {
            _isOnline = false;
            item.status = SyncItemStatus.failed;
            item.retryCount += 1;
            item.lastError = e.toString();
            item.nextAttemptAt =
                DateTime.now().add(backoffFor(item.retryCount));
          } else {
            // Server / schema rejection: count against dead-letter budget so failed writes don't loop endlessly
            item.retryCount += 1;
            item.rejectionCount += 1;
            if (item.rejectionCount >= maxServerRejections) {
              item.status = SyncItemStatus.dead;
              item.nextAttemptAt = null;
              item.lastError =
                  'Rejected by the server ${item.rejectionCount} times. Automatic sync stopped.';
            } else {
              item.status = SyncItemStatus.failed;
              item.nextAttemptAt =
                  DateTime.now().add(backoffFor(item.rejectionCount));
              item.lastError = e.toString();
            }
          }
        }

        await _saveToDisk();
        notifyListeners();
        // Do not run dependent writes past a failed parent transaction.
        if (item.status != SyncItemStatus.completed) break;
        // Brief debounce between queue items
        await Future.delayed(const Duration(milliseconds: 300));
      }
    } finally {
      await repo.closeSessionSnapshot();
      _isSyncing = false;
      _activeItemTitle = null;
      notifyListeners();
    }
    if (generation != _sessionGeneration && _isOnline) unawaited(triggerSync());
  }

  /// Dispatch an individual item to SupabaseRepository
  Future<bool> _dispatchItem(
      SyncQueueItem item, SupabaseRepository repo) async {
    final p = item.payload;

    switch (item.actionType) {
      case SyncActionType.shiftAdjustment:
        return await repo.syncShiftAdjustmentPayload(p);
      case SyncActionType.closingReadings:
        // Closing meter entries
        return await repo.syncClosingReadingsPayload(p);

      case SyncActionType.remittanceSubmission:
        return await repo.syncRemittancePayload(p);

      case SyncActionType.creditSale:
        return await repo.syncCreditSalePayload(p);

      case SyncActionType.fuelReturn:
        return await repo.syncFuelReturnPayload(p);

      case SyncActionType.dailyCashAudit:
        return await repo.syncDailyCashAuditPayload(p);

      case SyncActionType.branchExpense:
        return await repo.syncBranchExpensePayload(p);

      case SyncActionType.tankDipAudit:
        return await repo.syncTankDipPayload(p);

      case SyncActionType.fuelDelivery:
        return await repo.syncFuelDeliveryPayload(p);

      case SyncActionType.priceChange:
        return await repo.syncPriceChangePayload(p);

      case SyncActionType.salaryAdjustment:
        return await repo.syncSalaryAdjustmentPayload(p);

      case SyncActionType.bankDepositConfirmation:
        return await repo.syncBankDepositPayload(p);

      case SyncActionType.bankDepositRecord:
        return await repo.syncBankDepositRecordPayload(p);

      case SyncActionType.interimCashDrop:
        return await repo.syncInterimCashDropPayload(p);

      case SyncActionType.posTransaction:
        return await repo.syncPosTransactionPayload(p);

      case SyncActionType.evidencePhotoUpload:
        return await repo.syncEvidencePhotoPayload(p);
      case SyncActionType.evidencePhotoDelete:
        return await repo.deleteUnusedEvidence(p);

      case SyncActionType.evidencePhoto:
        return await repo.syncEvidencePhotoPayload(p);

      case SyncActionType.remittanceVerification:
        return await repo.syncRemittanceVerificationPayload(p);

      case SyncActionType.shortageAdjustment:
        return await repo.syncShortageAdjustmentPayload(p);

      case SyncActionType.creditRepayment:
        return await repo.syncCreditRepaymentPayload(p);

      case SyncActionType.tankStock:
        return await repo.syncTankStockPayload(p);

      case SyncActionType.notification:
        return await repo.syncNotificationPayload(p);

      case SyncActionType.shiftSession:
        return await repo.syncShiftSessionPayload(p);

      case SyncActionType.tankCreate:
        return await repo.syncTankCreatePayload(p);

      case SyncActionType.nozzleCreate:
        return await repo.syncNozzleCreatePayload(p);

      case SyncActionType.creditCustomerCreate:
        return await repo.syncCreditCustomerCreatePayload(p);

      case SyncActionType.staffCreate:
        return await repo.syncStaffCreatePayload(p);

      case SyncActionType.unknown:
        // Never replay a record whose intent this build cannot express.
        return false;
    }
  }

  /// Retry failed and dead-lettered items manually
  void retryFailedItems() {
    for (final item in _queue) {
      if (item.status == SyncItemStatus.failed ||
          item.status == SyncItemStatus.dead) {
        item.status = SyncItemStatus.pending;
        item.rejectionCount = 0;
        item.nextAttemptAt = null;
      }
    }
    _saveToDisk();
    notifyListeners();
    triggerSync();
  }

  /// Clear all queued and failed items
  void clearQueue() {
    _queue.clear();
    _saveToDisk();
    notifyListeners();
  }

  /// Clear completed items
  void clearCompleted() {
    _queue.removeWhere((e) => e.status == SyncItemStatus.completed);
    _saveToDisk();
    notifyListeners();
  }

  void _startPeriodicConnectivityCheck() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer =
        Timer.periodic(const Duration(seconds: 15), (timer) async {
      if (_disposed || _probing) return;
      final hasWork = pendingCount > 0 || failedCount > 0;
      if (!hasWork) {
        // Nothing to drain: only refresh the coarse online/offline signal
        // occasionally so an idle tablet is not polling the API.
        final last = _repository.lastProbeAt;
        final stale = last == null ||
            DateTime.now().difference(last) > const Duration(minutes: 1);
        if (!stale && _isOnline) return;
      }
      _probing = true;
      bool connected;
      try {
        connected = await _repository.probeConnectivity();
      } catch (_) {
        connected = false;
      } finally {
        _probing = false;
      }
      if (connected != _isOnline) {
        _isOnline = connected;
        notifyListeners();
      }
      // Includes unchanged connectivity: a refreshed token must be able to
      // resume work rejected when an earlier frozen JWT expired.
      if (_isOnline && !_isSyncing && (pendingCount > 0 || failedCount > 0)) {
        unawaited(triggerSync());
      }
    });
  }

  @visibleForTesting
  void stopPeriodicCheckForTesting() {
    _heartbeatTimer?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    _isOnline = false;
    _sessionGeneration++;
    _heartbeatTimer?.cancel();
    super.dispose();
  }
}
