import 'package:ajadico_gas/core/widgets/operations_workspace.dart';
import 'package:ajadico_gas/features/admin/company_overview_screen.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/notifications/notification_service.dart';
import 'package:ajadico_gas/core/security/kiosk_security_manager.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/widgets/forecourt_tank_gauge.dart';
import 'package:ajadico_gas/features/admin/bank_deposit_verification_screen.dart';
import 'package:ajadico_gas/features/admin/company_reports_screen.dart';
import 'package:ajadico_gas/features/admin/price_change_screen.dart';
import 'package:ajadico_gas/features/admin/staff_management_screen.dart';
import 'package:ajadico_gas/features/attendant/attendant_home_screen.dart';
import 'package:ajadico_gas/features/auth/login_screen.dart';
import 'package:ajadico_gas/features/onboarding/company_setup_screen.dart';
import 'package:ajadico_gas/features/cashier/daily_cash_count_screen.dart';
import 'package:ajadico_gas/features/manager/manager_dashboard_screen.dart';
import 'package:ajadico_gas/features/shell/app_shell.dart';
import 'package:ajadico_gas/models/bank_deposit.dart';
import 'package:ajadico_gas/models/company_onboarding.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    StationAppState.instance.clearSession();
  });

  tearDown(() {
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    StationAppState.instance.clearSession();
  });

  tearDownAll(() {
    KioskSecurityManager.instance.dispose();
    OfflineSyncService.instance.dispose();
  });

  Future<void> loadFonts(WidgetTester tester) async {
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      final cache = root == null
          ? File(Platform.resolvedExecutable).parent.parent.parent.parent
          : Directory('$root/bin/cache');
      final fonts = '${cache.path}/artifacts/material_fonts';
      final loader = FontLoader('Roboto');
      for (final weight in ['regular', 'medium', 'bold']) {
        final file = File('$fonts/roboto-$weight.ttf');
        if (await file.exists()) {
          loader.addFont(
              Future.value(ByteData.sublistView(await file.readAsBytes())));
        }
      }
      await loader.load();
      final icons = File('$fonts/MaterialIcons-Regular.otf');
      if (await icons.exists()) {
        await (FontLoader('MaterialIcons')
              ..addFont(Future.value(
                  ByteData.sublistView(await icons.readAsBytes()))))
            .load();
      }
    });
  }

  group('Full Application Smoke Test & Button Exercise Suite', () {
    testWidgets('Smoke Test: 1. Login Screen setup, methods, forms & keypad',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: LoginScreen(
          onLoginSuccess: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      // Verify sign-in method choice
      expect(find.text('Choose a sign-in method'), findsOneWidget);

      // Choose Management method
      await tester.tap(find.text('Management'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();

      // On management login screen
      expect(find.text('Management sign-in'), findsOneWidget);

      // Test text inputs (email & password)
      final textFields = find.byType(TextField);
      if (textFields.evaluate().length >= 2) {
        await tester.enterText(textFields.at(0), 'abawlor@gmail.com');
        await tester.pump();
        await tester.enterText(textFields.at(1), 'Admin@2026');
        await tester.pump();
      }

      // Test switch method back
      final switchBtn = find.text('Switch method');
      if (switchBtn.evaluate().isNotEmpty) {
        await tester.tap(switchBtn);
        await tester.pumpAndSettle();

        // Choose Station tablet
        await tester.tap(find.text('Station tablet'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
        await tester.pumpAndSettle();

        // Keypad entry test
        final key1 = find.widgetWithText(InkWell, '1');
        if (key1.evaluate().isNotEmpty) {
          await tester.tap(key1);
          await tester.pump();
        }
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 2. Company Reports Screen - All Tabs & Buttons',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'admin-01',
        displayName: 'Managing Director',
        fullName: 'Abawulor Dickson Admin',
        role: UserRole.director,
        stationName: 'Lekki Station',
      ));

      state.switchStation(const Station(
        id: 'st-01',
        code: 'LEKKI-01',
        name: 'Lekki Main Station',
      ));
      state.tanks.clear();
      state.tanks.add(LiveTankStock(
        code: 'T1',
        product: 'PMS',
        capacity: 45000,
        bookStock: 22000,
        physicalDip: 21900,
        lastDipTime: DateTime.now(),
      ));

      state.clearExpensesForTesting();
      state.addExpenseForTesting(BranchExpense(
        id: 'exp-smoke-01',
        category: 'Maintenance',
        amount: 15000,
        paymentSource: 'Cash Drawer',
        description: 'Nozzle calibration and filter wash',
        recordedBy: 'Babatunde L.',
        recordedByRole: 'manager',
        status: 'Pending Approval',
        recordedAt: DateTime.now(),
      ));

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: CompanyReportsScreen(
          onBack: () {},
          onOpenStationSetup: () {},
          onOpenCompanySetup: () {},
          onOpenStaffManagement: () {},
        ),
      ));
      await tester.pumpAndSettle();

      // Tab 0: Overview & Attached Stations
      expect(find.text('Financial overview'), findsOneWidget);

      // Test Flagged Issues banner review button
      final reviewIssuesBtn = find.text('Review Issues');
      if (reviewIssuesBtn.evaluate().isNotEmpty) {
        await tester.tap(reviewIssuesBtn);
        await tester.pumpAndSettle();
      }

      // Navigate to Tab 1: Flagged Issues
      await tester.tap(find.textContaining('Flagged Issues').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Pending Expense Approvals'), findsOneWidget);
      expect(find.text('Nozzle calibration and filter wash'), findsOneWidget);

      // Verify inline buttons: Approve, Reject
      final approveBtn = find.widgetWithText(ElevatedButton, 'Approve');
      final rejectBtn = find.widgetWithText(OutlinedButton, 'Reject');
      expect(approveBtn, findsOneWidget);
      expect(rejectBtn, findsOneWidget);

      // Navigate to Tab 2: Financials
      await tester.tap(find.text('Financials'));
      await tester.pumpAndSettle();
      expect(find.text('Shift records'), findsOneWidget);

      // Navigate to Tab 3: Fuel stock
      await tester.tap(find.textContaining('Fuel stock'));
      await tester.pumpAndSettle();
      expect(find.text('Tank reconciliation'), findsOneWidget);
      expect(find.byType(ForecourtTankGauge), findsOneWidget);

      // Test Actions: Refresh records & Period Selector
      final refreshBtn = find.byTooltip('Refresh records');
      expect(refreshBtn, findsOneWidget);
      await tester.tap(refreshBtn);
      await tester.pumpAndSettle();

      final dateFilterBtn =
          find.widgetWithIcon(OutlinedButton, Icons.date_range_outlined);
      expect(dateFilterBtn, findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'Smoke Test: 3. Company Setup Wizard 7 steps & Dashboard Button',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'fixture-director',
        displayName: 'Director',
        fullName: 'Test director',
        role: UserRole.director,
        stationName: '',
      ));

      var continued = false;

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: CompanySetupScreen.forTesting(
          onContinue: () => continued = true,
          onSignOut: () {},
          statusLoader: () async => CompanyOnboarding.fromJson({}),
        ),
      ));
      await tester.pumpAndSettle();

      // Check Dashboard top bar action button
      await tester.tap(find.byTooltip('Setup actions'));
      await tester.pumpAndSettle();
      final dashboardBtn = find.text('Back to dashboard');
      expect(dashboardBtn, findsOneWidget);
      await tester.tap(dashboardBtn);
      await tester.pumpAndSettle();
      expect(continued, isTrue);

      // Check Step 1 to 7 navigation
      expect(find.textContaining('Step 1 of 7'), findsOneWidget);
      for (var s = 0; s < 6; s++) {
        final nextBtn = find.text('Next step');
        if (nextBtn.evaluate().isNotEmpty) {
          await tester.ensureVisible(nextBtn);
          await tester.tap(nextBtn);
          await tester.pumpAndSettle();
        }
      }

      // Check Previous step button
      final prevBtn = find.text('Previous');
      if (prevBtn.evaluate().isNotEmpty) {
        await tester.ensureVisible(prevBtn);
        await tester.tap(prevBtn);
        await tester.pumpAndSettle();
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'Smoke Test: 4. Staff Management Screen search, filter & modals',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'admin-01',
        displayName: 'Director Dickson',
        fullName: 'Dickson Admin',
        role: UserRole.director,
        stationName: 'Headquarters',
      ));

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: StaffManagementScreen(
          onBack: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Manage your team'), findsOneWidget);

      // Search box exercise
      final searchInput = find.byType(TextField).first;
      await tester.enterText(searchInput, 'Dickson');
      await tester.pump();
      expect(find.byTooltip('Clear search'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();

      // "Add staff member" button
      final addStaffBtn =
          find.widgetWithText(ElevatedButton, 'Add staff member');
      expect(addStaffBtn, findsOneWidget);
      await tester.tap(addStaffBtn);
      await tester.pumpAndSettle();

      // Dialog opens (either station required alert or onboard form)
      final cancelOrClose = find.text('Close');
      if (cancelOrClose.evaluate().isNotEmpty) {
        await tester.tap(cancelOrClose);
        await tester.pumpAndSettle();
      } else {
        final cancelBtn = find.text('Cancel');
        if (cancelBtn.evaluate().isNotEmpty) {
          await tester.tap(cancelBtn);
          await tester.pumpAndSettle();
        }
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 5. Manager Dashboard & Modal Actions',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'mgr-01',
        displayName: 'Station Manager',
        fullName: 'Bello Salami Manager',
        role: UserRole.manager,
        stationName: 'Lekki Main Station',
      ));

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: ManagerDashboardScreen(
          onOpenVerificationQueue: () {},
          onOpenCashCount: () {},
          onOpenCreditCustomers: () {},
          onLogout: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Station overview'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 6. Cashier Workspace & Safe Cash Reconciliation',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'csh-01',
        displayName: 'Station Cashier',
        fullName: 'Amaka Cashier',
        role: UserRole.cashier,
        stationName: 'Lekki Main Station',
      ));

      // Daily Cash Count
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: DailyCashCountScreen(
          onBack: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(
          find.descendant(
              of: find.byType(AppBar), matching: find.text('Cash count')),
          findsOneWidget);

      // Test entering a denomination
      final numberFields = find.byType(TextField);
      if (numberFields.evaluate().isNotEmpty) {
        await tester.enterText(numberFields.first, '25');
        await tester.pump();
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 7. Bank Deposit Verification & Approvals',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'dir-01',
        displayName: 'Director',
        fullName: 'Admin Director',
        role: UserRole.director,
        stationName: 'Headquarters',
      ));

      state.clearDepositsForTesting();
      state.addDepositForTesting(BankDepositRecord(
        id: 'dep-smoke-01',
        stationId: 'st-01',
        stationName: 'Lekki Main Station',
        cashierName: 'Amaka Cashier',
        amount: 250000,
        bankName: 'Access Bank',
        tellerNumber: 'ACC-990011',
        slipUrl: 'evidence/slip_01.jpg',
        handedOverAt: DateTime.now(),
        status: 'awaiting_bank',
      ));

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: BankDepositVerificationScreen(
          onBack: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Lodgement approvals'), findsOneWidget);
      expect(find.text('Access Bank'), findsOneWidget);
      expect(find.text('ACC-990011'), findsOneWidget);

      // Filter chips: Awaiting, Confirmed, All, Discrepancy
      final confirmedChip = find.text('Confirmed');
      if (confirmedChip.evaluate().isNotEmpty) {
        await tester.tap(confirmedChip.first);
        await tester.pumpAndSettle();
      }

      final awaitingChip = find.text('Awaiting');
      if (awaitingChip.evaluate().isNotEmpty) {
        await tester.tap(awaitingChip.first);
        await tester.pumpAndSettle();
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 8. Attendant Home Screen, readings & drops',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);

      final attendant = const UserProfile(
        id: 'att-01',
        displayName: 'Chidi Attendant',
        fullName: 'Chidi Eze Attendant',
        role: UserRole.attendant,
        stationName: 'Lekki Main Station',
      );

      final state = StationAppState.instance;
      state.setCurrentUser(attendant);
      state.nozzles.clear();
      state.nozzles.add(NozzleItem(
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 5000,
        closingReading: 5500,
        pricePerLitre: 1050,
        isOpeningConfirmed: true,
      ));

      state.setAssignedShiftForTesting(
          pumps: List<NozzleItem>.of(state.nozzles));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: AttendantHomeScreen(
          user: attendant,
          onLogout: () {},
          onOpenClosingReadings: () {},
          onOpenRemittance: () {},
          onOpenCreditSale: () {},
          onOpenFuelReturn: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Your shift'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Smoke Test: 9. Price Change Screen form & submission preview',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);

      final state = StationAppState.instance;
      state.setCurrentUser(const UserProfile(
        id: 'dir-01',
        displayName: 'Director',
        fullName: 'Admin Director',
        role: UserRole.director,
        stationName: 'Headquarters',
      ));

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: PriceChangeScreen(
          onBack: () {},
          onSuccess: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Fuel prices'), findsOneWidget);

      // Enter price & instruction
      final inputs = find.byType(TextField);
      if (inputs.evaluate().isNotEmpty) {
        await tester.enterText(inputs.first, '1080');
        await tester.pump();
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'Smoke Test: 10. AppShell complete multi-role navigation & theme switch',
        (tester) async {
      await loadFonts(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);

      NotificationService.instance.dismissHeadsUp();

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: const AppShell(),
      ));
      await tester.pumpAndSettle();

      // Verify Login Screen initial mount
      expect(find.byType(LoginScreen), findsOneWidget);

      // Simulate successful Director login
      tester.widget<LoginScreen>(find.byType(LoginScreen)).onLoginSuccess(
          const UserProfile(
              id: 'smoke-director',
              displayName: 'Executive Director',
              fullName: 'Executive Director Admin',
              role: UserRole.director,
              stationName: 'All Stations'));
      await tester.pumpAndSettle();

      // Daily sign-in lands on the company-wide overview; setup is optional.
      expect(find.byType(CompanyOverviewScreen), findsOneWidget);
      tester
          .widget<OperationsWorkspace>(find.byType(OperationsWorkspace))
          .onSelect('companySetup');
      await tester.pumpAndSettle();
      expect(find.byType(CompanySetupScreen), findsOneWidget);

      // Skip wizard via Dashboard button
      await tester.tap(find.byTooltip('Setup actions'));
      await tester.pumpAndSettle();
      final dashboardBtn = find.text('Back to dashboard');
      expect(dashboardBtn, findsOneWidget);
      await tester.tap(dashboardBtn);
      await tester.pumpAndSettle();

      // Leaving setup returns to the company-wide home.
      expect(find.byType(CompanyOverviewScreen), findsOneWidget);

      // Test Sidebar navigation to "Fuel prices"
      final priceNav = find.text('Fuel prices');
      if (priceNav.evaluate().isNotEmpty) {
        await tester.tap(priceNav);
        await tester.pumpAndSettle();
        expect(find.byType(PriceChangeScreen), findsOneWidget);
      }

      // Test Sidebar navigation to "People & access"
      final peopleNav = find.text('People & access');
      if (peopleNav.evaluate().isNotEmpty) {
        await tester.tap(peopleNav);
        await tester.pumpAndSettle();
        expect(find.byType(StaffManagementScreen), findsOneWidget);
      }

      // Test Sidebar navigation to "Lodgement approvals"
      final depositsNav = find.text('Lodgement approvals');
      if (depositsNav.evaluate().isNotEmpty) {
        await tester.tap(depositsNav);
        await tester.pumpAndSettle();
        expect(find.byType(BankDepositVerificationScreen), findsOneWidget);
      }

      // Return to Financial overview
      final overviewNav = find.text('Financial overview');
      if (overviewNav.evaluate().isNotEmpty) {
        await tester.tap(overviewNav);
        await tester.pumpAndSettle();
        expect(find.byType(CompanyReportsScreen), findsOneWidget);
      }

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
