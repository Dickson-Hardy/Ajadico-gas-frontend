import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/utils/currency_formatter.dart';
import 'package:ajadico_gas/features/manager/expense_entry_screen.dart';
import 'package:ajadico_gas/features/manager/fuel_delivery_screen.dart';
import 'package:ajadico_gas/features/manager/manager_dashboard_screen.dart';
import 'package:ajadico_gas/features/manager/tank_changeover_dialog.dart';
import 'package:ajadico_gas/features/manager/tank_dip_screen.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/operations_policy.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'Manager UX tests: exception ordering, tank variance severity, delivery calculation preview, changeover confirmation and responsive action access',
      (tester) async {
    // Load bundled fonts to prevent missing glyph warnings in headless testing
    await tester.runAsync(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      final cache = root == null
          ? File(Platform.resolvedExecutable).parent.parent.parent.parent
          : Directory('$root/bin/cache');
      final loader = FontLoader('Roboto');
      for (final weight in ['regular', 'medium', 'bold']) {
        final font =
            File('${cache.path}/artifacts/material_fonts/roboto-$weight.ttf');
        if (await font.exists()) {
          loader.addFont(
              Future.value(ByteData.sublistView(await font.readAsBytes())));
        }
      }
      await loader.load();
      final icons = File(
          '${cache.path}/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (await icons.exists()) {
        final iconLoader = FontLoader('MaterialIcons');
        iconLoader.addFont(
            Future.value(ByteData.sublistView(await icons.readAsBytes())));
        await iconLoader.load();
      }
    });

    final state = StationAppState.instance;
    final sync = OfflineSyncService.instance;
    sync.setConnectivityForTesting(false);

    state.switchStation(const Station(
        id: 'station-manager-test',
        code: 'ABJ-01',
        name: 'Abuja Central Branch'));

    state.applyOperationsPolicy(OperationsPolicy(
      revision: 1,
      cashierApprovalLimit: 10000,
      managerApprovalLimit: 50000,
      expenseCategories: ['Maintenance', 'Stationery', 'Security', 'Fuel'],
    ));

    state.tanks.clear();
    state.tanks.add(LiveTankStock(
        code: 'T1',
        product: 'PMS',
        capacity: 45000,
        bookStock: 24000,
        physicalDip: 23850,
        lastDipTime: DateTime(2026, 10, 13),
        isInterlocked: true,
        isActiveSupply: true));
    state.tanks.add(LiveTankStock(
        code: 'T2',
        product: 'PMS',
        capacity: 45000,
        bookStock: 30000,
        physicalDip: 29800,
        lastDipTime: DateTime(2026, 10, 13),
        isInterlocked: true,
        isActiveSupply: false));

    state.nozzles.clear();
    state.nozzles.add(NozzleItem(
        id: 'nozzle-p1',
        displayName: 'Pump 1 PMS',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 12000,
        closingReading: 12600,
        pricePerLitre: 1050,
        isOpeningConfirmed: true));

    const managerUser = UserProfile(
      id: 'manager-bello',
      displayName: 'Bello Manager',
      fullName: 'Bello Danjuma',
      role: UserRole.manager,
      stationName: 'Abuja Central Branch',
    );
    state.setCurrentUser(managerUser);

    // ------------------------------------------------------------------------
    // SCENARIO 1: Manager Dashboard Exception-First Ordering & Action Queues
    // ------------------------------------------------------------------------
    await tester.binding.setSurfaceSize(const Size(1024, 900));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ManagerDashboardScreen(
        onLogout: () {},
        onOpenVerificationQueue: () {},
        onOpenCashCount: () {},
        onOpenCreditCustomers: () {},
        onOpenStaffManagement: () {},
        onOpenExpenseEntry: () {},
        onOpenFuelDelivery: () {},
        onOpenTankDip: () {},
      ),
    ));
    await tester.pumpAndSettle();

    // Verify "Needs attention" card appears prominently before charts and dials
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text('Station tasks'), findsOneWidget);
    expect(find.text('Abuja Central Branch · Active Station Scope'),
        findsOneWidget);
    expect(find.text('Shift accounts (0)'), findsOneWidget);
    expect(find.text('Count cash'), findsOneWidget);
    expect(find.text('Record a tank dip'), findsOneWidget);
    expect(
        find.widgetWithText(ActionChip, 'Record a delivery'), findsOneWidget);
    expect(find.text('Record bank lodgement'), findsOneWidget);

    // ------------------------------------------------------------------------
    // SCENARIO 2: Tank Dip Screen Variance Severity & Accounting Education
    // ------------------------------------------------------------------------
    // Yesterday's dip on T1 read 24,300 L when calculated stock was 24,050 L.
    // Calculated stock is now 24,000 L (50 L sold), so today should read 24,250 L.
    state.setTankDipHistoryForTesting([
      {
        'tank_code': 'T1',
        'product': 'PMS',
        'physical_dip_litres': 24300,
        'book_stock_litres': 24050,
        'recorded_at': '2026-10-12T06:30:00Z',
      }
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: TankDipScreen(onBack: () {}, onSuccess: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('How the dip check works'), findsOneWidget);
    expect(find.textContaining('Expected stock = your last dip'),
        findsOneWidget);
    expect(find.text('Expected now: 24,250.0 L'), findsOneWidget);
    expect(find.text('Sold since (net): 50.0 L'), findsOneWidget);
    // T2 has no earlier dip, so it starts the chain.
    expect(find.textContaining('First dip on this tank'), findsOneWidget);

    // A dip 50 L below the expected stock is short and flagged.
    await tester.enterText(find.byType(TextField).first, '24200');
    await tester.pump();
    expect(find.textContaining('Short by 50.0 L'), findsOneWidget);
    // Within the tolerance it is not flagged.
    await tester.enterText(find.byType(TextField).first, '24240');
    await tester.pump();
    expect(find.textContaining('Within 20 L'), findsOneWidget);
    state.setTankDipHistoryForTesting(const []);

    // ------------------------------------------------------------------------
    // SCENARIO 3: Fuel Delivery 3-Step Guided Workflow & Discrepancy Preview
    // ------------------------------------------------------------------------
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: FuelDeliveryScreen(onBack: () {}, onSuccess: () {}),
    ));
    await tester.pumpAndSettle();

    // Verify 3-step navigation tabs
    expect(find.text('1. Details'), findsOneWidget);
    expect(find.text('2. Measurements'), findsOneWidget);
    expect(find.text('3. Review'), findsOneWidget);
    expect(find.text('Proceed to Dip Measurements'), findsOneWidget);

    // Fill Step 0 fields
    final step0Fields = find.byType(TextFormField);
    expect(step0Fields, findsNWidgets(4));
    // Supplier
    await tester.enterText(step0Fields.at(0), 'TotalEnergies Marketing');
    // Waybill Number
    await tester.enterText(step0Fields.at(1), 'WB-889922');
    // Stated Litres
    await tester.enterText(step0Fields.at(2), '33000');
    // Purchase Price
    await tester.enterText(step0Fields.at(3), '950');
    await tester.pump();

    // Advance to Step 1
    await tester.tap(find.text('Proceed to Dip Measurements'));
    await tester.pumpAndSettle();

    // Should now be on Step 2: Physical Tank Dip Measurements
    expect(find.text('Step 2: Physical Tank Dip Measurements'), findsOneWidget);
    expect(find.text('Litres received'), findsOneWidget);
    expect(find.text('Difference from the waybill'), findsOneWidget);

    // Enter Dip Before and Dip After
    final step1Fields = find.byType(TextFormField);
    expect(step1Fields, findsNWidgets(2));
    await tester.enterText(step1Fields.at(0), '5000');
    await tester.enterText(step1Fields.at(1), '37000');
    await tester.pump();

    // Received = 37000 - 5000 = 32000. Discrepancy = 32000 - 33000 = -1000 (Shortage)
    expect(find.text(CurrencyFormatter.formatLitres(32000)), findsOneWidget);
    expect(find.textContaining('1,000.0 L'), findsOneWidget);

    // ------------------------------------------------------------------------
    // SCENARIO 4: Manifold Tank Changeover Confirmation & Twin Tanks
    // ------------------------------------------------------------------------
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: TankChangeoverDialog(state: state),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Switch supplying tank'), findsOneWidget);
    expect(find.text('PMS'), findsOneWidget);
    expect(find.text('1. Transition Meter Readings'), findsOneWidget);
    expect(
        find.text('2. Physical Dip Rod Verification (Litres)'), findsOneWidget);
    expect(find.text('3. Operational Justification / Reason'), findsOneWidget);

    // Test quick justification chip
    await tester.scrollUntilVisible(find.text('Low stock on active tank'), 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Low stock on active tank'));
    await tester.pump();

    // Authorize switch button
    await tester.scrollUntilVisible(
        find.textContaining('Authorize & Apply Switch'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Authorize & Apply Switch'), findsOneWidget);

    // ------------------------------------------------------------------------
    // SCENARIO 5: Expense Entry Screen Education & Approval Authority Preview
    // ------------------------------------------------------------------------
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ExpenseEntryScreen(onBack: () {}, onSuccess: () {}),
    ));
    await tester.pumpAndSettle();

    // Verify Educational Classification Guide
    expect(find.text('Which expense belongs here?'), findsOneWidget);
    expect(find.textContaining('Station expenses:'), findsOneWidget);
    expect(find.textContaining('Attendant expenses:'), findsOneWidget);

    // Verify Real-time Approval Authority Preview
    expect(find.text('Who needs to approve this?'), findsOneWidget);
    expect(find.text('After you save'), findsOneWidget);

    // Enter an expense amount under manager spending authority
    await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. 15,000'), '25000');
    await tester.pump();

    expect(find.text('Within your spending limit'), findsOneWidget);
    expect(find.text('Within limit'), findsOneWidget);

    // Enter an expense amount exceeding manager limit (e.g. 150,000)
    await tester.enterText(
        find.widgetWithText(TextFormField, 'e.g. 15,000'), '150000');
    await tester.pump();

    expect(find.text('Director approval needed'), findsOneWidget);
    expect(find.text('Director review'), findsOneWidget);

    // ------------------------------------------------------------------------
    // SCENARIO 6: Responsive Layout Verification at 320px with Scale 1.3
    // ------------------------------------------------------------------------
    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: ExpenseEntryScreen(onBack: () {}, onSuccess: () {}),
    ));
    await tester.pumpAndSettle();

    // Scroll to verify no overflow
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await tester.drag(scrollables.first, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);

    // Reset surface size and cancel timer
    sync.dispose();
    await tester.binding.setSurfaceSize(null);
  });
}
