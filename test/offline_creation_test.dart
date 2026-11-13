import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/offline/sync_queue_item.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
  });

  test('a tablet PIN is never persisted in plaintext', () {
    final hash = SupabaseRepository.hashPin('1234');
    expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(hash.length, 64);
    // Well known SHA-256 digest of "1234".
    expect(
        hash, '03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4');
    expect(SupabaseRepository.hashPin('1234'), hash);
    expect(SupabaseRepository.hashPin('1235'), isNot(hash));
    expect(SupabaseRepository.hashPin(' 1234 '), hash);
  });

  test('a queued staff onboarding keeps its own action type', () {
    final item = SyncQueueItem.fromJson({
      'id': 'queue-1',
      'actionType': 'staffCreate',
      'payload': <String, dynamic>{'id': 'profile-1'},
      'createdAt': DateTime(2026, 10, 21).toIso8601String(),
      'status': 'pending',
    });
    expect(item.actionType, SyncActionType.staffCreate);
    expect(item.humanTitle, 'Staff Onboarding');
    expect(item.isDead, isFalse);
  });

  test('offline staff onboarding is queued instead of being lost', () async {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-offline-staff', code: 'LAG-07', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
      id: 'dir-1',
      displayName: 'Amaka Director',
      fullName: 'Amaka Okoye',
      role: UserRole.director,
      stationName: 'HQ · Corporate',
    ));

    final created = await state.onboardStaff(
      fullName: 'Bola Attendant',
      displayName: 'Bola',
      role: UserRole.attendant,
      pin: '4321',
      stationCode: 'LAG-07',
    );

    expect(created, isNotNull);
    expect(created!.isPendingSync, isTrue);
    expect(state.staff.any((s) => s.id == created.id), isTrue);

    final queued = OfflineSyncService.instance.queue
        .where((i) => i.actionType == SyncActionType.staffCreate)
        .toList();
    expect(queued, isNotEmpty);
    final payload = queued.last.payload;
    expect(payload['id'], created.id);
    expect(payload['full_name'], 'Bola Attendant');
    expect(payload['role'], 'attendant');
    expect(payload['station_code'], 'LAG-07');
    // The queued credential is the digest, never the PIN itself.
    expect(payload['pin_hash'], isNot('4321'));
    expect(payload['pin_hash'], SupabaseRepository.hashPin('4321'));
  });
}
