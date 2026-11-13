import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ajadico_gas/core/network/supabase_repository.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/offline/sync_queue_item.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/credit_customer.dart';
import 'package:ajadico_gas/models/interim_cash_drop.dart';
import 'package:ajadico_gas/models/bank_deposit.dart';
import 'package:ajadico_gas/core/utils/business_day.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  test('multiple tariff cutoffs preserve every litre and each old sales value',
      () {
    final pump = NozzleItem(
        id: 'pump',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 100,
        pricePerLitre: 1000);
    pump.applyPriceCutoff(150, 1200);
    pump.applyPriceCutoff(175, 1300);
    pump.closingReading = 200;
    expect(pump.litresSold, 100);
    expect(pump.salesValue, 50 * 1000 + 25 * 1200 + 25 * 1300);
    final restored = NozzleItem.fromJson(
        jsonDecode(jsonEncode(pump.toJson())) as Map<String, dynamic>);
    expect(restored.salesValue, pump.salesValue);
    expect(() => pump.applyPriceCutoff(140, 1500), throwsArgumentError);
    expect(pump.salesValue, restored.salesValue);
  });
  test('Lagos business day crosses midnight at 23:00 UTC', () {
    expect(BusinessDay.key(DateTime.utc(2026, 10, 21, 22, 59)), '2026-10-21');
    expect(BusinessDay.key(DateTime.utc(2026, 10, 21, 23)), '2026-10-22');
  });
  test(
      'overnight handover excludes cash already carried into opening float and includes repayments',
      () async {
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'cash-rollover', code: 'ROLLOVER', name: 'Rollover'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
        id: 'rollover-cashier',
        displayName: 'Cashier',
        fullName: 'Cashier',
        role: UserRole.cashier,
        stationId: 'cash-rollover',
        stationName: 'Rollover'));
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));
    state.setCashBusinessDateForTesting(now);
    try {
      state.setOpeningCash(45000);
      state.addCashDropForTesting(InterimCashDrop(
          id: 'overnight-drop',
          shiftId: 'overnight',
          stationId: 'cash-rollover',
          attendantId: 'staff',
          attendantName: 'Staff',
          amount: 45000,
          status: 'acknowledged',
          createdAt: yesterday,
          acknowledgedAt: yesterday));
      state.addSubmissionForTesting(ShiftSubmission(
          id: 'overnight-submission',
          shiftId: 'overnight',
          attendantName: 'Staff',
          attendantId: 'staff',
          shiftType: 'Evening',
          submittedAt: yesterday,
          verifiedAt: now,
          nozzles: const [],
          expectedSalesValue: 75000,
          cashDeclared: 75000,
          posCardDeclared: 0,
          posTransferDeclared: 0,
          bankTransferDeclared: 0,
          creditSalesDeclared: 0,
          evidencePhotos: const [],
          status: 'Verified'));
      state.addDepositForTesting(BankDepositRecord(
          id: 'old-deposit',
          stationName: 'Rollover',
          amount: 5000,
          cashierName: 'Cashier',
          bankName: 'Test',
          handedOverAt: yesterday));
      expect(state.totalVerifiedCashReceipts, 30000);
      expect(state.totalInterimDropsForSafeReconciliation, 0);
      expect(state.totalHandedOverDeposits, 0);
      expect(state.expectedClosingCash, 75000);
      state.creditCustomers.add(const CreditCustomer(
          id: 'cash-customer',
          name: 'Customer',
          outstanding: 10000,
          lastRepayment: 'None',
          dueDate: '30 days',
          status: CustomerCreditStatus.current));
      state.recordCreditRepayment(customerId: 'cash-customer', amount: 3000);
      expect(state.expectedClosingCash, 78000);
      expect(
          () => state.recordCreditRepayment(
              customerId: 'cash-customer', amount: 8000),
          throwsArgumentError);
    } finally {
      state.setCashBusinessDateForTesting(null);
      state.clearSession();
    }
  });
  test(
      'logout and re-login recover shift identity, meters and completion flags',
      () async {
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    final state = StationAppState.instance;
    await state.initializeLocalPersistence();
    state.switchStation(
        const Station(
            id: 'recovery-station', code: 'RECOVERY', name: 'Recovery'),
        refresh: false);
    const user = UserProfile(
        id: 'recovery-attendant',
        displayName: 'Staff',
        fullName: 'Staff',
        role: UserRole.attendant,
        stationId: 'recovery-station',
        stationName: 'Recovery');
    state.setCurrentUser(user);
    final shift = state.currentShiftId;
    state.nozzles.add(NozzleItem(
        id: 'pump',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 100,
        closingReading: 150,
        pricePerLitre: 1000,
        isOpeningConfirmed: true));
    state.markClosingReadingsSubmitted();
    await state.flushShiftWorkspace();
    state.clearSession();
    state.nozzles.clear();
    state.setCurrentUser(user);
    expect(state.currentShiftId, shift);
    expect(state.nozzles.single.closingReading, 150);
    expect(state.nozzles.single.isOpeningConfirmed, isTrue);
    expect(state.closingReadingsSubmitted, isTrue);
    state.clearSession();
  });
  test(
      'enqueue acknowledges only after persistence and rolls back a rejected write',
      () async {
    final client = SupabaseClient('https://test.invalid', 'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    final repo = SupabaseRepository.forTesting(client,
        endpoint: 'https://test.invalid', publishableKey: 'test');
    final persisted = Completer<bool>();
    final sync = OfflineSyncService.forTesting(
        repository: repo,
        dispatch: (_, __) async => true,
        persist: (_) => persisted.future);
    var acknowledged = false;
    final enqueue = sync.enqueue(
        actionType: SyncActionType.creditRepayment,
        payload: {'id': 'repayment'}).then((_) => acknowledged = true);
    await Future<void>.delayed(Duration.zero);
    expect(acknowledged, isFalse);
    persisted.complete(true);
    await enqueue;
    expect(acknowledged, isTrue);
    sync.dispose();
    final rejected = OfflineSyncService.forTesting(
        repository: repo,
        dispatch: (_, __) async => true,
        persist: (_) async => false);
    await expectLater(
        rejected
            .enqueue(actionType: SyncActionType.creditRepayment, payload: {}),
        throwsStateError);
    expect(rejected.queue, isEmpty);
    rejected.dispose();
    await client.dispose();
  });
}
