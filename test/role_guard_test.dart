import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/offline/sync_queue_item.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

UserProfile staff(String id, UserRole role) => UserProfile(
      id: id,
      displayName: '$id $role',
      fullName: '$id $role',
      role: role,
      stationName: 'Lagos',
    );

Matcher restrictedTo(String roles) => throwsA(isA<StateError>().having(
    (e) => e.message, 'message', contains('restricted to $roles')));

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
  });

  test('an attendant cannot verify their own shift handover', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-1', code: 'LAG-21', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('att-1', UserRole.attendant));

    final queued = OfflineSyncService.instance.queue.length;
    expect(
        () => state.verifyShiftSubmission(
            submissionId: 'sub-1', cashierComment: 'looks fine'),
        restrictedTo('cashier'));
    // A refused decision must never reach the outbox.
    expect(OfflineSyncService.instance.queue.length, queued);
  });

  test('a cashier cannot authorise a retail price change', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-2', code: 'LAG-22', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('cash-1', UserRole.cashier));

    final queued = OfflineSyncService.instance.queue.length;
    expect(
        () => state.authorizePriceChange(
            product: 'PMS',
            newPrice: 720,
            reason: 'director directive',
            meterSnapshots: const {}),
        restrictedTo('manager, director'));
    expect(OfflineSyncService.instance.queue.length, queued);
  });

  test('a manager changes prices only at their own station', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-own', code: 'LAG-31', name: 'Lagos'),
        refresh: false);
    UserProfile manager(String station) => UserProfile(
        id: 'mgr-price',
        displayName: 'Manager',
        fullName: 'Manager',
        role: UserRole.manager,
        stationId: station,
        stationName: 'Lagos');

    state.setCurrentUser(manager('station-guard-other'));
    final queued = OfflineSyncService.instance.queue.length;
    expect(
        () => state.authorizePriceChange(
            product: 'PMS',
            newPrice: 950,
            reason: 'Depot price change',
            meterSnapshots: const {}),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('own station'))));
    expect(OfflineSyncService.instance.queue.length, queued);

    state.setCurrentUser(manager('station-guard-own'));
    state.authorizePriceChange(
        product: 'PMS',
        newPrice: 950,
        reason: 'Depot price change',
        meterSnapshots: const {});
    expect(state.pmsPrice, 950);
    expect(
        OfflineSyncService.instance.queue
            .skip(queued)
            .where((i) => i.actionType == SyncActionType.priceChange)
            .length,
        1);
  });

  test('only a director can approve or waive a salary deduction', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-3', code: 'LAG-23', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('mgr-1', UserRole.manager));

    expect(() => state.approveSalaryDeduction('adj-1'),
        restrictedTo('director'));
    expect(() => state.waiveShortage('adj-1'), restrictedTo('director'));
  });

  test('a manager cannot reset a staff PIN or change staff access', () async {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-4', code: 'LAG-24', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('mgr-1', UserRole.manager));

    expect(await state.resetStaffPin(profileId: 'p-1', newPin: '1234'), isFalse);
    expect(await state.toggleStaffStatus(profileId: 'p-1', isActive: false),
        isFalse);
  });

  test('only an attendant records interim cash drops and POS payments',
      () async {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-5', code: 'LAG-25', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('cash-1', UserRole.cashier));

    final queued = OfflineSyncService.instance.queue.length;
    expect(await state.recordInterimCashDrop(amount: 50000), isNull);
    expect(
        await state.recordPosTransaction(
            paymentChannel: 'pos_card', amount: 25000),
        isNull);
    expect(OfflineSyncService.instance.queue.length, queued);
  });

  test('a cashier cannot record a fuel delivery or a tank dip audit', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-6', code: 'LAG-26', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(staff('cash-1', UserRole.cashier));

    expect(
        () => state.recordFuelDelivery(
            tankCode: 'T1',
            supplier: 'Total',
            waybillNumber: 'WB-1',
            statedLitres: 5000,
            dipBefore: 1000,
            dipAfter: 6000,
            purchasePrice: 200),
        restrictedTo('manager'));
    expect(
        () => state.recordTankDipAudit(
            tankCode: 'T1', physicalDipLitres: 4000, dipStickCm: 12),
        restrictedTo('manager'));
  });

  test('a signed out identity cannot record money movements', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-guard-7', code: 'LAG-27', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(UserProfile.signedOut);

    expect(
        () => state.recordClosingReadings(const {1: 500}),
        restrictedTo('attendant'));
    expect(
        () => state.submitRemittance(
            cash: 1000,
            posCard: 0,
            posTransfer: 0,
            bankTransfer: 0,
            credit: 0,
            evidencePhotos: const []),
        restrictedTo('attendant'));
  });
}
