import 'package:ajadico_gas/core/widgets/operations_workspace.dart';
import 'package:ajadico_gas/features/credit/credit_customers_screen.dart';
import 'package:ajadico_gas/features/manager/manager_dashboard_screen.dart';
import 'package:ajadico_gas/features/admin/staff_management_screen.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/notifications/notification_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/widgets/morning_dip_reminder.dart';
import 'package:ajadico_gas/features/auth/login_screen.dart';
import 'package:ajadico_gas/features/shell/app_shell.dart';
import 'package:ajadico_gas/features/manager/tank_dip_screen.dart';
import 'package:ajadico_gas/features/cashier/verify_submission_screen.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

const manager = UserProfile(
    id: 'daily-manager',
    displayName: 'Manager',
    fullName: 'Test Manager',
    role: UserRole.manager,
    stationName: 'Main Station',
    stationId: 'daily-station',
    cashierEnabled: true);
LiveTankStock tank() => LiveTankStock(
    code: 'T1',
    product: 'PMS',
    capacity: 40000,
    bookStock: 10000,
    physicalDip: 10000,
    lastDipTime: DateTime.now());

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
    final state = StationAppState.instance;
    state.clearSession();
    state.switchStation(
        const Station(id: 'daily-station', code: 'DAY', name: 'Main Station'),
        refresh: false);
    state.setCurrentUser(manager);
    state.tanks
      ..clear()
      ..add(tank());
  });
  test('cashier permission is separate from manager identity and defaults off',
      () {
    expect(manager.role, UserRole.manager);
    expect(manager.canActAsCashier, isTrue);
    expect(manager.withCashierEnabled(false).canActAsCashier, isFalse);
    expect(manager.withCashierEnabled(false).id, manager.id);
    expect(manager.withCashierEnabled(false).stationId, manager.stationId);
    final state = StationAppState.instance;
    state.setCurrentUser(manager.withCashierEnabled(false));
    final before = OfflineSyncService.instance.queue.length;
    expect(() => state.setOpeningCash(100), throwsStateError);
    expect(() => state.recordCreditRepayment(customerId: 'unknown', amount: 1),
        throwsStateError);
    expect(OfflineSyncService.instance.queue.length, before);
  });
  test(
      'a setup or stock timestamp cannot complete the daily dip; day changes at Lagos midnight',
      () {
    final state = StationAppState.instance;
    final t = state.tanks.single;
    final beforeMidnight = DateTime.parse('2026-10-28T22:59:59Z');
    final afterMidnight = DateTime.parse('2026-10-28T23:00:00Z');
    expect(state.dailyDipConfirmed(t, beforeMidnight), isFalse);
    t.lastDailyDipAt = beforeMidnight;
    expect(state.dailyDipConfirmed(t, beforeMidnight), isTrue);
    expect(state.dailyDipConfirmed(t, afterMidnight), isFalse);
  });
  test(
      'a manager dip is saved durably and shown as pending, separate from server confirmation',
      () async {
    final state = StationAppState.instance;
    final t = state.tanks.single;
    await state.recordTankDipAudit(
        tankCode: t.code, physicalDipLitres: 9900, dipStickCm: 20);
    expect(state.dailyDipQueued(t, DateTime.now()), isTrue);
    expect(state.dailyDipConfirmed(t, DateTime.now()), isFalse);
    final saved = OfflineSyncService.instance.queue
        .lastWhere((item) => item.payload['tank_code'] == t.code);
    expect(saved.payload['recorded_at'].toString(), endsWith('Z'));
    expect(t.bookStock, 10000);
    expect(t.physicalDip, 9900);
    final stranger = manager.withCashierEnabled(false);
    state.setCurrentUser(UserProfile(
        id: 'another-manager',
        displayName: 'Other',
        fullName: 'Other',
        role: stranger.role,
        stationId: manager.stationId,
        stationName: manager.stationName));
    expect(state.dailyDipQueued(t, DateTime.now()), isFalse);
  });
  for (final width in [320.0, 390.0, 1440.0]) {
    testWidgets(
        'manager can switch workspaces and open daily dips without blocking cashier work at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        final root =
            File(Platform.resolvedExecutable).parent.parent.parent.parent;
        final loader = FontLoader('Roboto');
        for (final weight in ['regular', 'medium', 'bold']) {
          final font =
              File('${root.path}/artifacts/material_fonts/roboto-$weight.ttf');
          if (await font.exists())
            loader.addFont(
                Future.value(ByteData.sublistView(await font.readAsBytes())));
        }
        await loader.load();
      });
      NotificationService.instance.dismissHeadsUp();
      await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const AppShell()));
      await tester.pumpAndSettle();
      tester
          .widget<LoginScreen>(find.byType(LoginScreen))
          .onLoginSuccess(manager);
      await tester.pumpAndSettle();
      expect(find.byType(MorningDipReminder), findsOneWidget);
      expect(find.textContaining('Sales can continue.'), findsOneWidget);
      await tester.tap(find.byType(DropdownButton<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cashier workspace').last);
      await tester.pumpAndSettle();
      expect(find.byType(VerifySubmissionScreen), findsOneWidget);
      expect(StationAppState.instance.currentUser.role, UserRole.manager);
      expect(StationAppState.instance.currentUser.id, manager.id);
      expect(find.byType(MorningDipReminder), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('End shift session?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      tester
          .widget<OperationsWorkspace>(find.byType(OperationsWorkspace))
          .onSelect('creditCustomers');
      await tester.pumpAndSettle();
      expect(find.byType(CreditCustomersScreen), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      tester
          .widget<OperationsWorkspace>(find.byType(OperationsWorkspace))
          .onSelect('verifySubmission');
      await tester.pumpAndSettle();
      expect(find.byType(VerifySubmissionScreen), findsOneWidget);

      await tester.tap(find.text('Record / view tank dips'));
      await tester.pumpAndSettle();
      expect(find.byType(TankDipScreen), findsOneWidget);
      expect(
          find.text(StationAppState.instance.dailyDipQueued(
                  StationAppState.instance.tanks.single, DateTime.now())
              ? 'Saved on this device - waiting to sync'
              : 'Morning dip still to record today'),
          findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '9900');
      await tester.tap(find.byType(DropdownButton<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cashier workspace').last);
      await tester.pumpAndSettle();
      expect(find.text('Leave this page?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(TankDipScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(ManagerDashboardScreen), findsOneWidget);
      expect(find.text('Leave this page?'), findsNothing);
      await tester.tap(find.text('Record / view tank dips'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '9900');
      await tester.tap(find.byType(DropdownButton<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cashier workspace').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard and continue'));
      await tester.pumpAndSettle();
      expect(find.byType(VerifySubmissionScreen), findsOneWidget);
      StationAppState.instance
          .setCurrentUser(manager.withCashierEnabled(false));
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButton<bool>), findsNothing);
      expect(find.byType(ManagerDashboardScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
          id: 'access-director',
          displayName: 'Director',
          fullName: 'Director',
          role: UserRole.director,
          stationName: 'HQ'));
      state.setStaffForTesting([manager.withCashierEnabled(false)]);
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: StaffManagementScreen(onBack: () {})));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Actions for Test Manager'));
      await tester.tap(find.byTooltip('Actions for Test Manager'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cashier access'));
      await tester.tap(find.text('Cashier access'));
      await tester.pumpAndSettle();
      expect(find.text('Also works as cashier'), findsOneWidget);
      expect(
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isFalse);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isTrue);
      await tester.tap(find.text('Save access'));
      await tester.pumpAndSettle();
      expect(state.staff.single.cashierEnabled, isFalse);
      expect(find.text('Could not save access. Connect and try again.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
