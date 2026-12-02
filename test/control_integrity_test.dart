import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/offline/sync_queue_item.dart';
import 'package:ajadico_gas/features/admin/price_change_screen.dart';
import 'package:ajadico_gas/models/interim_cash_drop.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

const director = UserProfile(
    id: 'director',
    displayName: 'Director',
    fullName: 'Director',
    role: UserRole.director,
    stationName: 'Test');

ShiftSubmission submission(
        {String id = 'submission',
        String shift = 'shift',
        double expected = 100,
        double cash = 100,
        double card = 0,
        List<String> evidence = const []}) =>
    ShiftSubmission(
        id: id,
        shiftId: shift,
        attendantId: 'attendant',
        attendantName: 'Staff',
        shiftType: 'Morning',
        submittedAt: DateTime.now(),
        nozzles: const [],
        expectedSalesValue: expected,
        cashDeclared: cash,
        posCardDeclared: card,
        posTransferDeclared: 0,
        bankTransferDeclared: 0,
        creditSalesDeclared: 0,
        evidencePhotos: evidence);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    final state = StationAppState.instance;
    state.clearSession();
    state.switchStation(
        const Station(id: 'control-station', code: 'CONTROL', name: 'Test'),
        refresh: false);
    state.clearSubmissionsForTesting();
    state.clearCashDropsForTesting();
    state.nozzles.clear();
    state.tanks.clear();
    state.setCurrentUser(director);
  });
  tearDown(() => StationAppState.instance.clearSession());
  tearDownAll(() => OfflineSyncService.instance.dispose());

  test('failed acknowledgement does not accept cash or unblock a handover',
      () async {
    final state = StationAppState.instance;
    final drop = InterimCashDrop(
        id: 'drop',
        shiftId: 'shift',
        stationId: 'CONTROL',
        attendantId: 'attendant',
        attendantName: 'Staff',
        amount: 100,
        status: 'pending',
        createdAt: DateTime.now());
    state.addCashDropForTesting(drop);
    expect(await state.acknowledgeCashDrop(drop.id), isFalse);
    expect(drop.status, 'pending');
    expect(drop.acknowledgedAt, isNull);
    expect(state.totalInterimDropsForSafeReconciliation, 0);
    expect(state.verificationBlocker(submission(), ''), contains('pending'));
  });

  test('failed interlock saves preserve station and tank configuration',
      () async {
    final state = StationAppState.instance;
    final old = state.hasInterlockedTanks;
    final tank = LiveTankStock(
        code: 'T1',
        product: 'PMS',
        capacity: 1000,
        bookStock: 500,
        physicalDip: 500,
        lastDipTime: DateTime.now());
    state.tanks.add(tank);
    expect(await state.updateStationInterlockConfig(!old), isFalse);
    expect(state.hasInterlockedTanks, old);
    expect(await state.updateTankInterlockConfig('T1', true), isFalse);
    expect(tank.isInterlocked, isFalse);
  });

  test(
      'verification rejects missing proof and unremarked variance before mutating',
      () {
    final state = StationAppState.instance;
    final missing = submission(cash: 80, card: 20);
    state.addSubmissionForTesting(missing);
    expect(
        () => state.verifyShiftSubmission(
            submissionId: missing.id, cashierComment: 'Checked'),
        throwsStateError);
    expect(missing.status, 'Pending Verification');
    final shortage = submission(id: 'shortage', cash: 90);
    state.addSubmissionForTesting(shortage);
    expect(
        () => state.verifyShiftSubmission(
            submissionId: shortage.id, cashierComment: '  '),
        throwsStateError);
    expect(shortage.status, 'Pending Verification');
    expect(
        state.verificationBlocker(
            shortage, 'Counted twice; shortage confirmed'),
        isNull);
  });

  test('a pending drop for another shift does not block this shift', () {
    final state = StationAppState.instance;
    state.addCashDropForTesting(InterimCashDrop(
        id: 'other-drop',
        shiftId: 'other-shift',
        stationId: 'CONTROL',
        attendantId: 'attendant',
        attendantName: 'Staff',
        amount: 50,
        status: 'pending',
        createdAt: DateTime.now()));
    expect(state.verificationBlocker(submission(), ''), isNull);
  });

  testWidgets('blank price cutoff is rejected without changing the tariff',
      (tester) async {
    final state = StationAppState.instance;
    state.nozzles.add(NozzleItem(
        id: 'pump',
        displayName: 'Pump One',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 100,
        pricePerLitre: 1000));
    final previous = state.pmsPrice;
    var succeeded = false;
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: PriceChangeScreen(
            onBack: () {}, onSuccess: () => succeeded = true)));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1200');
    await tester.enterText(fields.at(1), 'Authorized increase');
    await tester.enterText(fields.at(2), '');
    await tester.ensureVisible(find.text('Apply price'));
    await tester.tap(find.text('Apply price'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply new price'));
    await tester.pumpAndSettle();
    expect(find.textContaining('that is not lower than its current reading'),
        findsOneWidget);
    expect(state.pmsPrice, previous);
    expect(state.nozzles.single.openingReading, 100);
    expect(succeeded, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('discarding unsent evidence cancels bytes and durably queues deletion',
      () async {
    final client = SupabaseClient('https://test.invalid', 'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    final repo = SupabaseRepository.forTesting(client,
        endpoint: 'https://test.invalid', publishableKey: 'test');
    var stored = '';
    var rejectWrite = false;
    final sync = OfflineSyncService.forTesting(
        repository: repo,
        persist: (value) async {
          if (rejectWrite) return false;
          stored = value;
          return true;
        },
        dispatch: (_, __) async => true);
    const owner = QueueOwner('staff', 'auth', 'station', 1);
    await sync.enqueue(
        actionType: SyncActionType.evidencePhotoUpload,
        payload: {
          'bucket': 'expense-receipts',
          'path': 'station/staff/photo.jpg',
          'imageBase64': 'unused-image-bytes'
        },
        owner: owner);
    await sync.discardEvidence(
        bucket: 'expense-receipts',
        path: 'station/staff/photo.jpg',
        owner: owner);
    expect(sync.queue.single.actionType, SyncActionType.evidencePhotoDelete);
    expect(stored, isNot(contains('unused-image-bytes')));
    expect(sync.queue.single.ownerProfileId, 'staff');
    await sync.enqueue(
        actionType: SyncActionType.evidencePhotoUpload,
        payload: {
          'bucket': 'expense-receipts',
          'path': 'station/staff/retained.jpg',
          'imageBase64': 'selected-image-bytes'
        },
        owner: owner);
    rejectWrite = true;
    await expectLater(
        sync.discardEvidence(
            bucket: 'expense-receipts',
            path: 'station/staff/retained.jpg',
            owner: owner),
        throwsStateError);
    expect(
        sync.queue
            .where(
                (item) => item.payload['path'] == 'station/staff/retained.jpg')
            .single
            .actionType,
        SyncActionType.evidencePhotoUpload);
    expect(stored, contains('selected-image-bytes'));
    sync.dispose();
    await client.dispose();
  });
}
