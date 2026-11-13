import 'package:ajadico_gas/features/staff/staff_records_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/features/cashier/verify_submission_screen.dart';
import 'package:ajadico_gas/models/interim_cash_drop.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';
import 'support/cash_visibility_fixture.dart';

void main() {
  testWidgets(
      'cashier sees names and pumps before handover and must enter a count before confirming',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = StationAppState.instance;
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
    state.clearSession();
    state.switchStation(
        const Station(id: station, code: 'MAIN', name: 'Main Station'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
        id: 'cashier',
        displayName: 'Cashier',
        fullName: 'Cashier',
        role: UserRole.cashier,
        stationId: station,
        stationName: 'Main Station'));
    for (final row in rows())
      state.addCashDropForTesting(InterimCashDrop.fromJson(row));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: VerifySubmissionScreen(
            onBack: () {}, onVerified: () {}, showBackButton: false)));
    await tester.pumpAndSettle();
    expect(find.text('Cash submitted - awaiting confirmation (4)'),
        findsOneWidget);
    expect(find.text('Attendant 1'), findsOneWidget);
    expect(find.text('Attendant 4'), findsOneWidget);
    expect(find.textContaining('Assigned pumps: PMS Pump 1, PMS Pump 2'),
        findsWidgets);
    expect(find.byTooltip('Back'), findsNothing);
    await tester.tap(find.text('Count and review cash').first);
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Confirm cash received');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
        find.widgetWithText(TextField, 'Actual cash counted (₦)'), '22000');
    await tester.pumpAndSettle();
    expect(find.text('Flag for correction'), findsOneWidget);
    await tester.tap(find.text('Flag for correction'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a short explanation.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.clearSession();
  });
  testWidgets(
      'an attendant can view and correct flagged cash from My records without an active shift',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = StationAppState.instance;
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
    state.clearSession();
    state.switchStation(
        const Station(id: station, code: 'MAIN', name: 'Main Station'),
        refresh: false);
    state.setCurrentUser(const UserProfile(
        id: 'attendant-0',
        displayName: 'Amina',
        fullName: 'Amina Bello',
        role: UserRole.attendant,
        stationId: station,
        stationName: 'Main Station'));
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final flagged = {
      ...rows().first,
      'attendant_name': 'Amina Bello',
      'amount': 50000,
      'original_amount': 50000,
      'counted_amount': 48000,
      'needs_correction': true,
      'revision': 1,
      'review_note': 'Counted two thousand less'
    };
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: StaffRecordsScreen(
            onBack: () {},
            loader: (_, __) async => {
                  'profile': {'full_name': 'Amina Bello', 'base_salary': 70000},
                  'sales_total': 0,
                  'shifts': [],
                  'cash_submissions': [flagged],
                  'adjustments': [],
                  'payroll': []
                })));
    await tester.pumpAndSettle();
    expect(state.hasAssignedShift, isFalse);
    expect(find.text('Flagged - waiting for attendant correction'),
        findsOneWidget);
    await tester.ensureVisible(find.text('Correct and resubmit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Correct and resubmit'));
    await tester.pumpAndSettle();
    expect(find.text('Correct cash submission'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Correct cash amount (₦)'), '48000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resubmit for review'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a short explanation.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    state.clearSession();
  });
}
