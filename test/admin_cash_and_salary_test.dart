import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/features/admin/admin_cash_and_salary_screen.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final state = StationAppState.instance;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
    state.clearSession();
    state.switchStation(
        const Station(
            id: 'admin-test-station', code: 'ADTEST', name: 'Main Station'),
        refresh: false);
  });
  void role(UserRole role) => state.setCurrentUser(UserProfile(
      id: 'actor',
      displayName: 'Actor',
      fullName: 'Actor',
      role: role,
      stationName: 'Main Station'));
  Map<String, dynamic> fixture() => {
        'admins': [
          {'id': 'admin-1', 'name': 'Admin One'}
        ],
        'staff': [
          {
            'id': 'staff-1',
            'name': 'Amina',
            'role': 'attendant',
            'amount': 45000
          }
        ],
        'handovers': [
          {
            'id': 'cash-1',
            'sender_name': 'Branch cashier',
            'recipient_id': 'actor',
            'recipient_name': 'Actor',
            'amount': 120000,
            'business_date': '2026-11-03',
            'created_at': '2026-11-03T18:00:00Z',
            'status': 'pending',
            'notes': 'Day cash'
          },
          {
            'id': 'cash-2',
            'sender_name': 'Branch manager',
            'recipient_id': 'other-admin',
            'recipient_name': 'Other admin',
            'amount': 80000,
            'business_date': '2026-11-03',
            'created_at': '2026-11-03T18:00:00Z',
            'status': 'pending',
            'notes': ''
          },
        ],
        'salaries': [
          {
            'id': 'salary-1',
            'employee_name': 'Amina',
            'amount': 45000,
            'period_start': '2026-11-01',
            'approved_by_name': 'Admin One',
            'approved_at': '2026-11-03',
            'approval_note': 'November salary',
            'status': 'approved'
          }
        ],
      };
  Future<void> show(WidgetTester tester,
      {bool salaries = false, AdminWorkAction? action}) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: AdminCashAndSalaryScreen(
            salaries: salaries,
            onBack: () {},
            loader: (_, __, ___) async => fixture(),
            action: action)));
    await tester.pumpAndSettle();
  }

  test('four roles have distinct cash, stock and salary authority', () async {
    for (final role in UserRole.values) {
      final user = UserProfile(
          id: 'x',
          displayName: 'x',
          fullName: 'x',
          role: role,
          stationName: 'Main');
      expect(user.canActAsCashier, role == UserRole.cashier);
      expect(user.canRecordDailyDip, role == UserRole.manager);
      expect(user.canRecordDelivery,
          [UserRole.manager, UserRole.director].contains(role));
      expect(user.canHandCashToAdmin,
          [UserRole.manager, UserRole.cashier].contains(role));
      expect(user.canApproveSalary, role == UserRole.director);
    }
    role(UserRole.director);
    expect(
        () => state.verifyShiftSubmission(
            submissionId: 'none', cashierComment: 'Override'),
        throwsStateError);
    await expectLater(
        state.recordTankDipAudit(
            tankCode: 'T1', physicalDipLitres: 1, dipStickCm: 1),
        throwsStateError);
  });
  testWidgets('admin sees all handovers and can review only their own receipt',
      (tester) async {
    role(UserRole.director);
    await show(tester);
    expect(find.text('Record cash handover'), findsNothing);
    expect(find.text('Review cash received'), findsOneWidget);
    await tester.tap(find.text('Review cash received'));
    await tester.pumpAndSettle();
    expect(find.text('Cash counted'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
  testWidgets(
      'cashier records a named handover; failures retain the entry and retry identity',
      (tester) async {
    role(UserRole.cashier);
    final entries = <Map<String, dynamic>>[];
    await show(tester, action: (operation, entry) async {
      entries.add(Map.of(entry));
      throw StateError('Connection interrupted');
    });
    await tester.tap(find.text('Record cash handover'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin One').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '25000');
    final save = find.widgetWithText(FilledButton, 'Record cash handover').last;
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Connection interrupted'), findsOneWidget);
    expect(entries.single['recipient_id'], 'admin-1');
    expect(entries.single['amount'], 25000);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(entries[0]['id'], entries[1]['id']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
  testWidgets(
      'cashier can mark an approved salary paid but cannot approve salaries',
      (tester) async {
    role(UserRole.cashier);
    Map<String, dynamic>? sent;
    await show(tester, salaries: true, action: (op, entry) async {
      expect(op, 'pay');
      sent = entry;
    });
    expect(find.text('Approve salary'), findsNothing);
    await tester.tap(find.text('Mark salary paid'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Receipt 001');
    await tester
        .tap(find.widgetWithText(FilledButton, 'Mark salary paid').last);
    await tester.pumpAndSettle();
    expect(sent?['id'], 'salary-1');
    expect(sent?['payment_source'], 'branch_cash');
    expect(sent?['payment_reference'], 'Receipt 001');
    expect(tester.takeException(), isNull);
  });
  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets('salary review fits $width with enlarged text', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      role(UserRole.director);
      await show(tester, salaries: true);
      expect(find.text('Approve salary'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
