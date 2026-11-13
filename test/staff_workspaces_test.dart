import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/widgets/operations_workspace.dart';
import 'package:ajadico_gas/core/widgets/pump_editor_dialog.dart';
import 'package:ajadico_gas/features/admin/company_overview_screen.dart';
import 'package:ajadico_gas/features/auth/login_screen.dart';
import 'package:ajadico_gas/features/onboarding/company_setup_screen.dart';
import 'package:ajadico_gas/features/shell/app_shell.dart';
import 'package:ajadico_gas/features/staff/staff_records_screen.dart';
import 'package:ajadico_gas/features/manager/pump_assignments_screen.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

UserProfile user(UserRole role) => UserProfile(
    id: 'workspace-${role.name}',
    displayName: 'Test Staff',
    fullName: 'Test Staff',
    role: role,
    stationId: 'station-1',
    stationName: 'Main Station');
Future<void> fonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final root = File(Platform.resolvedExecutable).parent.parent.parent.parent;
    final loader = FontLoader('Roboto');
    for (final weight in ['regular', 'medium', 'bold']) {
      final f =
          File('${root.path}/artifacts/material_fonts/roboto-$weight.ttf');
      if (await f.exists())
        loader
            .addFont(Future.value(ByteData.sublistView(await f.readAsBytes())));
    }
    await loader.load();
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
    final state = StationAppState.instance;
    state.clearSession();
    state.switchStation(
        const Station(id: 'station-1', code: 'MAIN', name: 'Main Station'),
        refresh: false);
    state.nozzles.clear();
    state.tanks.clear();
  });
  testWidgets(
      'director lands on all stations and onboarding stays an optional destination',
      (tester) async {
    await fonts(tester);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const AppShell()));
    await tester.pumpAndSettle();
    tester
        .widget<LoginScreen>(find.byType(LoginScreen))
        .onLoginSuccess(user(UserRole.director));
    await tester.pumpAndSettle();
    expect(find.byType(CompanyOverviewScreen), findsOneWidget);
    expect(find.byType(CompanySetupScreen), findsNothing);
    tester
        .widget<OperationsWorkspace>(find.byType(OperationsWorkspace))
        .onSelect('companySetup');
    await tester.pumpAndSettle();
    expect(find.byType(CompanySetupScreen), findsOneWidget);
    tester
        .widget<CompanySetupScreen>(find.byType(CompanySetupScreen))
        .onContinue();
    await tester.pumpAndSettle();
    expect(find.byType(CompanyOverviewScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
      'overview shows both stations and company totals independent of the selected station',
      (tester) async {
    await fonts(tester);
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    StationAppState.instance.setCurrentUser(user(UserRole.director));
    Station? chosen;
    Map<String, dynamic> row(String id, String name, int amount) => {
          'id': id,
          'code': id,
          'name': name,
          'is_active': true,
          'today_sales': amount,
          'stock_litres': amount,
          'pending_handovers': 1,
          'pending_deposits': 0,
          'active_staff': 2,
          'active_shifts': 1,
          'pumps': 2,
          'dips_missing': 1
        };
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: CompanyOverviewScreen(
            onSetup: () {},
            onPeople: () {},
            onStation: (station) => chosen = station,
            loader: () async => {
                  'business_date': '2026-10-28',
                  'stations': [
                    row('A', 'Station A', 1000),
                    row('B', 'Station B', 2000)
                  ]
                })));
    await tester.pumpAndSettle();
    expect(find.text('Station A'), findsWidgets);
    expect(find.text('Station B'), findsWidgets);
    expect(find.textContaining('3,000'), findsWidgets);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('station-report-B')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('station-report-B')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('station-report-B')));
    expect(chosen?.id, 'B');
    expect(tester.takeException(), isNull);
  });
  for (final width in [320.0, 390.0]) {
    testWidgets(
        'unassigned staff can open My records at $width without starting sales',
        (tester) async {
      await fonts(tester);
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
          MaterialApp(theme: AppTheme.lightTheme, home: const AppShell()));
      await tester.pumpAndSettle();
      tester
          .widget<LoginScreen>(find.byType(LoginScreen))
          .onLoginSuccess(user(UserRole.attendant));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for your pump assignment'), findsOneWidget);
      expect(StationAppState.instance.hasAssignedShift, isFalse);
      expect(() => StationAppState.instance.confirmOpeningReading(1),
          throwsStateError);
      await tester.tap(find.text('My records').last);
      await tester.pumpAndSettle();
      expect(find.byType(StaffRecordsScreen), findsOneWidget);
      expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
  testWidgets(
      'personal records separate sales from salary and pending shortages',
      (tester) async {
    await fonts(tester);
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    StationAppState.instance.setCurrentUser(user(UserRole.attendant));
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: StaffRecordsScreen(
            onBack: () {},
            loader: (_, __) async => {
                  'profile': {
                    'id': 'me',
                    'full_name': 'My account',
                    'base_salary': 50000
                  },
                  'sales_total': 300000,
                  'shifts': [
                    {
                      'id': 'mine',
                      'created_at': '2026-10-28T08:00:00Z',
                      'status': 'submitted',
                      'expected_sales_value': 300000,
                      'variance': -1000
                    }
                  ],
                  'adjustments': [
                    {
                      'id': 'short',
                      'adjustment_type': 'shortage',
                      'status': 'Pending Review',
                      'amount': 1000,
                      'created_at': '2026-10-28T08:00:00Z'
                    }
                  ],
                  'payroll': []
                })));
    await tester.pumpAndSettle();
    expect(find.text('My account'), findsOneWidget);
    expect(find.textContaining('300,000'), findsWidgets);
    await tester.tap(find.text('Pay and shortages'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a confirmed salary deduction'),
        findsOneWidget);
    expect(find.textContaining('Pending Review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'editing an existing pump exposes the starting meter and requires a correction reason',
      (tester) async {
    await fonts(tester);
    final state = StationAppState.instance;
    state.setCurrentUser(user(UserRole.director));
    final pump = NozzleItem(
        id: 'pump-1',
        displayName: 'Pump 1',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 100,
        pricePerLitre: 1000);
    state.nozzles.add(pump);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: PumpEditorDialog(pump: pump))));
    await tester.pumpAndSettle();
    final reading =
        find.widgetWithText(TextFormField, 'Actual opening meter reading (L)');
    expect(reading, findsOneWidget);
    await tester.enterText(reading, '120');
    await tester.pumpAndSettle();
    expect(
        find.widgetWithText(
            TextFormField, 'Reason for the starting meter change'),
        findsOneWidget);
    await tester.tap(find.text('Save pump'));
    await tester.pumpAndSettle();
    expect(
        find.text('Enter a short reason for this correction.'), findsOneWidget);
    expect(pump.openingReading, 100);
    expect(tester.takeException(), isNull);
  });
  testWidgets('manager can select more than one pump before assigning a shift',
      (tester) async {
    await fonts(tester);
    StationAppState.instance.setCurrentUser(user(UserRole.manager));
    List<String>? assigned;
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: PumpAssignmentsScreen(
            onBack: () {},
            loader: (_, __, ___) async => {
                  'staff': [
                    {'id': 'staff-a', 'name': 'Staff A'}
                  ],
                  'pumps': [
                    {
                      'id': 'p1',
                      'name': 'Pump 1',
                      'product': 'PMS',
                      'meter': 100
                    },
                    {
                      'id': 'p2',
                      'name': 'Pump 2',
                      'product': 'AGO',
                      'meter': 200
                    }
                  ],
                  'assignments': []
                },
            saver: (station, staff, pumps, day, slot) async {
              assigned = List.of(pumps);
              return true;
            })));
    await tester.pumpAndSettle();
    await tester
        .tap(find.widgetWithText(DropdownButtonFormField<String>, 'Attendant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff A').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(CheckboxListTile).at(0));
    await tester.tap(find.byType(CheckboxListTile).at(0));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).at(0))
            .value,
        isTrue);
    await tester.ensureVisible(find.byType(CheckboxListTile).at(1));
    await tester.tap(find.byType(CheckboxListTile).at(1));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).at(1))
            .value,
        isTrue);
    await tester.scrollUntilVisible(find.text('Assign 2 pumps'), 100,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Assign 2 pumps'));
    await tester.pumpAndSettle();
    expect(assigned, unorderedEquals(['p1', 'p2']));
    expect(tester.takeException(), isNull);
  });
}
