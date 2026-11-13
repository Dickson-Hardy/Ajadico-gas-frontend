import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/models/bank_deposit.dart';
import 'package:ajadico_gas/models/interim_cash_drop.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

InterimCashDrop drop({
  required String id,
  required String shiftId,
  required double amount,
  String status = 'acknowledged',
}) {
  return InterimCashDrop(
    id: id,
    shiftId: shiftId,
    stationId: 'LAG-01',
    attendantId: 'att-1',
    attendantName: 'Musa Attendant',
    amount: amount,
    status: status,
    createdAt: DateTime(2026, 10, 21, 9),
  );
}

ShiftSubmission submission({
  required String id,
  required String shiftId,
  required double cashDeclared,
  required String status,
}) {
  return ShiftSubmission(
    id: id,
    shiftId: shiftId,
    attendantName: 'Musa Attendant',
    attendantId: 'att-1',
    shiftType: 'Morning',
    submittedAt: DateTime(2026, 10, 21, 14),
    nozzles: const [],
    expectedSalesValue: cashDeclared,
    cashDeclared: cashDeclared,
    posCardDeclared: 0,
    posTransferDeclared: 0,
    bankTransferDeclared: 0,
    creditSalesDeclared: 0,
    evidencePhotos: const [],
    status: status,
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    StationAppState.instance
        .setCashBusinessDateForTesting(DateTime(2026, 10, 21));
  });
  tearDown(() {
    StationAppState.instance.setCashBusinessDateForTesting(null);
    StationAppState.instance.clearSession();
  });

  test(
      'safe-cash equation excludes drops that a verified shift already declares',
      () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-safe-cash', code: 'LAG-01', name: 'Lagos'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
      id: 'att-1',
      displayName: 'Musa Attendant',
      fullName: 'Musa Ibrahim',
      role: UserRole.attendant,
      stationName: 'Lagos',
    ));

    final shiftA = state.currentShiftId;

    state.addCashDropForTesting(
        drop(id: 'drop-a1', shiftId: shiftA, amount: 45000));
    state.addCashDropForTesting(
        drop(id: 'drop-a2', shiftId: shiftA, amount: 30000));
    state.addCashDropForTesting(
        drop(id: 'drop-b1', shiftId: 'shift-b', amount: 20000));
    state.addCashDropForTesting(drop(
        id: 'drop-b2', shiftId: 'shift-b', amount: 90000, status: 'pending'));

    // Every acknowledged drop, whatever its shift.
    expect(state.totalAcknowledgedInterimDrops, 45000 + 30000 + 20000);

    // A verified shift declares its cash as "acknowledged drops + final
    // handover", so its own drops must not be added to the station equation a
    // second time.
    state.addSubmissionForTesting(submission(
      id: 'sub-a',
      shiftId: shiftA,
      cashDeclared: 75000,
      status: 'Verified',
    ));

    expect(state.totalVerifiedCashReceipts, 75000);
    expect(state.totalInterimDropsForSafeReconciliation, 20000);
    expect(state.totalUnverifiedInterimDrops, 20000);
    expect(state.expectedClosingCash, 75000 + 20000);
  });

  test('printed safe-cash equation equals the computed expected closing cash',
      () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-safe-cash-2', code: 'LAG-02', name: 'Abuja'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
      id: 'att-1',
      displayName: 'Musa Attendant',
      fullName: 'Musa Ibrahim',
      role: UserRole.attendant,
      stationName: 'Abuja',
    ));

    state.addCashDropForTesting(
        drop(id: 'drop-c1', shiftId: 'shift-c', amount: 125000));
    state.addSubmissionForTesting(submission(
      id: 'sub-c',
      shiftId: 'shift-c',
      cashDeclared: 310000,
      status: 'Pending Verification',
    ));
    state.addDepositForTesting(BankDepositRecord(
      id: 'dep-1',
      stationName: 'Lagos',
      amount: 40000,
      cashierName: 'Amaka Cashier',
      bankName: 'Zenith',
      handedOverAt: DateTime(2026, 10, 21, 16),
    ));

    // The equation the cashier sees: opening + drops + verified handovers
    // - cash expenses - bank handovers.
    final printedEquation = state.openingCash +
        state.totalInterimDropsForSafeReconciliation +
        state.totalVerifiedCashReceipts -
        state.totalPhysicalCashExpenses -
        state.totalHandedOverDeposits;

    expect(printedEquation, state.expectedClosingCash);
    expect(state.totalHandedOverDeposits, 40000);
    expect(state.expectedClosingCash, 125000 - 40000);
  });
}
