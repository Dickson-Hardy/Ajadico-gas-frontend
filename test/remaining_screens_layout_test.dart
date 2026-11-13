import 'package:ajadico_gas/features/cashier/bank_deposit_dialog.dart';
import 'package:ajadico_gas/features/attendant/remittance_screen.dart';
import 'package:ajadico_gas/features/attendant/pump_expense_screen.dart';
import 'package:ajadico_gas/features/attendant/fuel_return_screen.dart';
import 'package:ajadico_gas/features/attendant/credit_sale_screen.dart';
import 'package:ajadico_gas/features/credit/credit_customers_screen.dart';
import 'package:ajadico_gas/features/admin/attendant_salary_ledger_screen.dart';
import 'package:ajadico_gas/features/admin/company_reports_screen.dart';
import 'package:ajadico_gas/features/admin/bank_deposit_verification_screen.dart';
import 'package:ajadico_gas/features/admin/staff_management_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets(
        'remaining screens fit $width and keep guidance and controls reachable',
        (tester) async {
      final previousErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        FlutterError.dumpErrorToConsole(details);
        previousErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousErrorHandler);
      SharedPreferences.setMockInitialValues({});
      final state = StationAppState.instance;
      final sync = OfflineSyncService.instance;
      sync.stopPeriodicCheckForTesting();
      state.clearSession();
      state.setCurrentUser(const UserProfile(
          id: 'qa-director',
          displayName: 'Director',
          fullName: 'Director',
          role: UserRole.director,
          stationName: 'Test station'));
      state.tanks.clear();
      state.nozzles.clear();
      state.tanks.add(LiveTankStock(
          code: 'T1',
          product: 'PMS',
          capacity: 45000,
          bookStock: 8000,
          physicalDip: 7900,
          lastDipTime: DateTime(2026, 10, 27)));
      state.nozzles.add(NozzleItem(
          id: 'qa-meter',
          nozzleNumber: 1,
          productName: 'PMS',
          tankCode: 'T1',
          openingReading: 10000,
          pricePerLitre: 1000,
          isOpeningConfirmed: true));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        state.clearSession();
        sync.stopPeriodicCheckForTesting();
      });
      void back() {}
      final forms = <Widget>[
        StaffManagementScreen(onBack: back),
        CreditCustomersScreen(onBack: back),
        BankDepositVerificationScreen(onBack: back),
        CompanyReportsScreen(onBack: back),
        AttendantSalaryLedgerScreen(onBack: back),
        CreditSaleScreen(onBack: back, onSuccess: back),
        FuelReturnScreen(onBack: back, onSuccess: back),
        PumpExpenseScreen(onBack: back, onSuccess: back),
        RemittanceScreen(onBack: back, onSubmitSuccess: back),
        BankDepositDialog(availableCash: 250000, onDepositRecorded: back),
      ];
      final layoutFailures = <String>[];
      for (final form in forms) {
        await tester
            .pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: form));
        await tester.pumpAndSettle();
        final loadError = tester.takeException();
        if (loadError != null)
          layoutFailures.add('${form.runtimeType} at $width: $loadError');
        expect(find.byTooltip(form is BankDepositDialog ? 'Close' : 'Back'),
            form is BankDepositDialog ? findsOneWidget : findsNothing);
        {
          await tester.tap(find.text('How to complete this'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('How to complete this'));
          await tester.pumpAndSettle();
        }
        // Scroll the actual form to its final content; the actions stay outside
        // that scroll area, including when the mobile guidance is expanded.
        final scroll = find
            .byWidgetPredicate((widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.vertical)
            .hitTestable()
            .last;
        await tester.drag(scroll, const Offset(0, -3000));
        await tester.pumpAndSettle();
        final scrollError = tester.takeException();
        if (scrollError != null)
          layoutFailures
              .add('${form.runtimeType} scrolled at $width: $scrollError');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
      expect(layoutFailures, isEmpty);
    });
  }
}
