import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/features/manager/tank_dip_screen.dart';
import 'package:ajadico_gas/features/manager/fuel_delivery_screen.dart';
import 'package:ajadico_gas/features/manager/expense_entry_screen.dart';
import 'package:ajadico_gas/features/admin/price_change_screen.dart';
import 'package:ajadico_gas/features/cashier/daily_cash_count_screen.dart';
import 'package:ajadico_gas/features/attendant/closing_readings_screen.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets(
        'operational forms fit $width and keep help and actions reachable',
        (tester) async {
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
        TankDipScreen(onBack: back, onSuccess: back),
        FuelDeliveryScreen(onBack: back, onSuccess: back),
        ExpenseEntryScreen(onBack: back, onSuccess: back),
        PriceChangeScreen(onBack: back, onSuccess: back),
        DailyCashCountScreen(onBack: back),
        ClosingReadingsScreen(onBack: back, onSubmitSuccess: back),
      ];
      for (final form in forms) {
        await tester
            .pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: form));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull,
            reason: '${form.runtimeType} at $width');
        expect(find.byTooltip('Back'), findsNothing);
        {
          await tester.tap(find.text('How to complete this'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('How to complete this'));
          await tester.pumpAndSettle();
        }
        if (form is TankDipScreen) {
          final measured = find.byType(TextField).first;
          await tester.ensureVisible(measured);
          await tester.enterText(measured, '8100');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: 'Entered dip at $width');
          expect(
              find.text('Difference (measured − calculated):'), findsOneWidget);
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
        expect(tester.takeException(), isNull,
            reason: '${form.runtimeType} scrolled');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });
  }
}
