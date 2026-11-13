import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/offline/sync_queue_item.dart';

/// Reliability of the durable outbox: exponential backoff, a dead-letter
/// budget for records the server keeps refusing, and never replaying a
/// queued action this build cannot dispatch.
void main() {
  late SupabaseClient client;
  late SupabaseRepository repo;

  Future<void> identity(String id) => client.auth.setInitialSession(jsonEncode({
        'access_token': 'test-only-token-$id',
        'refresh_token': 'test-only-refresh',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
        'user': {
          'id': id,
          'aud': 'authenticated',
          'app_metadata': {},
          'user_metadata': {},
          'created_at': DateTime(2026).toIso8601String()
        }
      }));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.retryBackoffBase = Duration.zero;
    client = SupabaseClient(
        'https://test.invalid', 'test-only-public-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    await identity('auth-relief');
    repo = SupabaseRepository.forTesting(client,
        endpoint: 'https://test.invalid',
        publishableKey: 'test-only-public-key');
  });

  tearDown(() async {
    OfflineSyncService.retryBackoffBase = const Duration(seconds: 15);
    await client.dispose();
  });

  Future<void> settle(OfflineSyncService sync) async {
    for (var i = 0; i < 200 && sync.isSyncing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('an unknown queued action type is parked, never replayed as a payment',
      () {
    final item = SyncQueueItem.fromJson({
      'id': 'legacy-1',
      'actionType': 'legacyMysteryAction',
      'payload': {'shift_id': 'shift-1'},
      'createdAt': DateTime(2026).toIso8601String(),
      'status': 'pending',
      'retryCount': 0,
    });
    expect(item.actionType, SyncActionType.unknown);
    expect(item.status, SyncItemStatus.dead);
    expect(item.isDead, isTrue);
    expect(item.lastError, contains('Unsupported queued action type'));
    expect(item.humanTitle, 'Unsupported Queued Record');
  });

  test('retry backoff doubles from 15 seconds and is capped at 15 minutes',
      () {
    OfflineSyncService.retryBackoffBase = const Duration(seconds: 15);
    expect(OfflineSyncService.backoffFor(1).inSeconds, 15);
    expect(OfflineSyncService.backoffFor(2).inSeconds, 30);
    expect(OfflineSyncService.backoffFor(3).inSeconds, 60);
    expect(OfflineSyncService.backoffFor(4).inSeconds, 120);
    expect(OfflineSyncService.backoffFor(5).inSeconds, 240);
    expect(OfflineSyncService.backoffFor(6).inSeconds, 480);
    expect(OfflineSyncService.backoffFor(7).inSeconds, 900);
    expect(OfflineSyncService.backoffFor(30).inSeconds, 900);
  });

  test('a record the server keeps refusing is dead-lettered, then reviewable',
      () async {
    final attempts = <String>[];
    final sync = OfflineSyncService.forTesting(
        repository: repo,
        dispatch: (item, snapshot) async {
          attempts.add(item.id);
          return false;
        });
    sync.bindOwner(
        profileId: 'staff-a', authUserId: 'auth-relief', stationId: 'branch');
    await sync.enqueue(
        actionType: SyncActionType.branchExpense,
        payload: const {'id': 'EXP-1'},
        explicitId: 'exp-1');

    // Five server refusals exhaust the dead-letter budget.
    for (var attempt = 0; attempt < 5; attempt++) {
      sync.setConnectivityForTesting(true);
      await sync.triggerSync();
      await settle(sync);
    }

    expect(attempts, hasLength(5));
    expect(sync.queue, hasLength(1));
    expect(sync.queue.single.status, SyncItemStatus.dead);
    expect(sync.deadCount, 1);
    expect(sync.queue.single.rejectionCount, 5);
    expect(sync.queue.single.nextAttemptAt, isNull);
    expect(sync.statusInfo.isAllSynced, isFalse);

    // A dead record is never replayed automatically.
    await sync.triggerSync();
    await settle(sync);
    expect(attempts, hasLength(5));

    // An operator retry revives it and gives it a fresh budget.
    sync.retryFailedItems();
    await settle(sync);
    expect(attempts, hasLength(6));
    expect(sync.queue.single.status, SyncItemStatus.failed);
    expect(sync.queue.single.rejectionCount, 1);
    expect(sync.deadCount, 0);

    sync.dispose();
  });

  test('a transport failure backs off without spending the rejection budget',
      () async {
    final attempts = <String>[];
    final sync = OfflineSyncService.forTesting(
        repository: repo,
        dispatch: (item, snapshot) async {
          attempts.add(item.id);
          throw StateError('SocketException: connection failed');
        });
    sync.bindOwner(
        profileId: 'staff-a', authUserId: 'auth-relief', stationId: 'branch');
    await sync.enqueue(
        actionType: SyncActionType.branchExpense,
        payload: const {'id': 'EXP-2'},
        explicitId: 'exp-2');

    for (var attempt = 0; attempt < 6; attempt++) {
      sync.setConnectivityForTesting(true);
      await sync.triggerSync();
      await settle(sync);
    }

    expect(attempts.length, greaterThanOrEqualTo(5));
    expect(sync.queue.single.status, SyncItemStatus.failed);
    expect(sync.queue.single.rejectionCount, 0);
    expect(sync.queue.single.retryCount, greaterThanOrEqualTo(5));
    expect(sync.deadCount, 0);

    sync.dispose();
  });
}
