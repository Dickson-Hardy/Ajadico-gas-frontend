import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/features/admin/bank_deposit_verification_screen.dart';
import 'package:ajadico_gas/features/admin/company_reports_screen.dart';
import 'package:ajadico_gas/features/admin/price_change_screen.dart';
import 'package:ajadico_gas/features/admin/staff_management_screen.dart';
import 'package:ajadico_gas/features/admin/station_setup_screen.dart';
import 'package:ajadico_gas/models/bank_deposit.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/operations_policy.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  testWidgets('Director workspace operations, governance and audit review',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sync = OfflineSyncService.instance;
    sync.stopPeriodicCheckForTesting();
    sync.setConnectivityForTesting(false);

    // Load bundled fonts to ensure glyph metrics match native hosts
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
    state.clearSession();
    state.switchStation(const Station(
      id: 'st-ikeja-01',
      code: 'IKJ-01',
      name: 'Ikeja Mega Station',
      address: 'Obafemi Awolowo Way, Ikeja',
      hasInterlockedTanks: true,
    ));

    state.applyOperationsPolicy(OperationsPolicy(
      revision: 1,
      cashierApprovalLimit: 10000,
      managerApprovalLimit: 50000,
      expenseCategories: ['Maintenance', 'Stationery', 'Security', 'Fuel'],
    ));

    state.setCurrentUser(const UserProfile(
      id: 'fixture-director-01',
      displayName: 'Director Alabi',
      fullName: 'Alabi Johnson',
      role: UserRole.director,
      stationName: 'Ikeja Mega Station',
    ));

    state.tanks.clear();
    state.tanks.addAll([
      LiveTankStock(
        code: 'T1',
        product: 'PMS',
        capacity: 45000,
        bookStock: 25000,
        physicalDip: 24980,
        lastDipTime: DateTime(2026, 10, 16),
        isInterlocked: true,
        isActiveSupply: true,
      ),
      LiveTankStock(
        code: 'T2',
        product: 'AGO',
        capacity: 30000,
        bookStock: 18000,
        physicalDip: 17950,
        lastDipTime: DateTime(2026, 10, 16),
        isInterlocked: false,
        isActiveSupply: true,
      ),
    ]);

    state.nozzles.clear();
    state.nozzles.addAll([
      NozzleItem(
        id: 'nozzle-p1',
        displayName: 'Pump 1 (PMS)',
        nozzleNumber: 1,
        productName: 'PMS',
        tankCode: 'T1',
        openingReading: 12000.0,
        closingReading: 12500.0,
        pricePerLitre: 850.0,
        isOpeningConfirmed: true,
      ),
      NozzleItem(
        id: 'nozzle-p2',
        displayName: 'Pump 2 (AGO)',
        nozzleNumber: 2,
        productName: 'AGO',
        tankCode: 'T2',
        openingReading: 8000.0,
        closingReading: 8300.0,
        pricePerLitre: 1100.0,
        isOpeningConfirmed: true,
      ),
    ]);

    // ------------------------------------------------------------------------
    // SCENARIO 1: Station Setup Screen (Tanks, Opening Baseline, Pumps, Prices)
    // ------------------------------------------------------------------------
    final viewports = [
      (1024.0, 768.0, 1.0),
      (390.0, 844.0, 1.0),
      (320.0, 700.0, 1.3),
    ];

    for (final (w, h, scale) in viewports) {
      await tester.binding.setSurfaceSize(Size(w, h));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(w, h),
            textScaler: TextScaler.linear(scale),
          ),
          child: StationSetupScreen(onBack: () {}),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Tanks and fuel'), findsOneWidget);
      expect(find.text('Starting stock & tank dips'), findsOneWidget);
      expect(find.text('Pump connections'), findsOneWidget);
      expect(find.text('Fuel prices'), findsOneWidget);
      expect(find.text('Review station setup'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // ------------------------------------------------------------------------
    // SCENARIO 2: Retail Price Change Screen & Dual-Custody Governance
    // ------------------------------------------------------------------------
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PriceChangeScreen(onBack: () {}, onSuccess: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Fuel prices'), findsOneWidget);
    expect(find.text('Only authorised staff can change prices'), findsOneWidget);
    expect(find.text('New prices start when saved'), findsOneWidget);
    expect(find.text('Meter readings at price change'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // ------------------------------------------------------------------------
    // SCENARIO 3: Staff Management & Access Architecture Scoping
    // ------------------------------------------------------------------------
    for (final (w, h, scale) in viewports) {
      await tester.binding.setSurfaceSize(Size(w, h));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(w, h),
            textScaler: TextScaler.linear(scale),
          ),
          child: StaffManagementScreen(onBack: () {}),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Staff access'), findsOneWidget);
      expect(find.text('Staff accounts & PINs'), findsOneWidget);
      expect(find.text('Assigned station'), findsOneWidget);
      expect(find.text('Roles & responsibilities'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Add staff member'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // ------------------------------------------------------------------------
    // SCENARIO 4: Bank Deposit Verification & Confirmation Alert
    // ------------------------------------------------------------------------
    state.clearDepositsForTesting();
    state.addDepositForTesting(BankDepositRecord(
      id: 'dep-test-01',
      stationId: 'st-ikeja-01',
      stationName: 'Ikeja Mega Station',
      cashierName: 'Fatima Cashier',
      amount: 350000,
      bankName: 'First Bank of Nigeria',
      tellerNumber: 'TEL-8899',
      slipUrl: 'evidence/slip_01.jpg',
      handedOverAt: DateTime(2026, 10, 16, 14, 30),
      status: 'awaiting_bank',
    ));

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: BankDepositVerificationScreen(onBack: () {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Confirm money received by the bank'), findsOneWidget);
    expect(find.text('Check deposits against bank alerts'), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Flag'), findsOneWidget);

    // Tap confirm to verify dual-custody verification dialog
    await tester.ensureVisible(find.text('Confirm'));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm bank credit alert?'), findsOneWidget);
    expect(find.textContaining('Dual-custody action'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // ------------------------------------------------------------------------
    // SCENARIO 5: Consolidated Company Reports & Executive View
    // ------------------------------------------------------------------------
    for (final (w, h, scale) in viewports) {
      await tester.binding.setSurfaceSize(Size(w, h));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(w, h),
            textScaler: TextScaler.linear(scale),
          ),
          child: CompanyReportsScreen(onBack: () {}),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Financial overview'), findsOneWidget);
      expect(find.text('Company-wide view'), findsOneWidget);
      expect(find.text('Verified sales'), findsOneWidget);
      expect(find.text('Recorded expenses'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Clean up
    await tester.pumpWidget(const SizedBox.shrink());
    state.clearSession();
    sync.stopPeriodicCheckForTesting();
    await tester.binding.setSurfaceSize(null);
  });
}
