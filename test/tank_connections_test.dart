import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';
import 'package:ajadico_gas/features/manager/tank_changeover_dialog.dart';
import 'package:ajadico_gas/features/manager/tank_connections_dialog.dart';

void main() {
  test('routing changes preserve the full shift and completed tariff intervals',
      () {
    final old = NozzleItem(
        id: 'pump',
        displayName: 'North',
        nozzleNumber: 1,
        productName: 'DPK',
        tankCode: 'K1',
        openingReading: 150,
        closingReading: 200,
        pricePerLitre: 1000,
        carriedLitres: 30,
        carriedSalesValue: 27000,
        isOpeningConfirmed: true);
    final switched = old.withSupplyingTank('K3');
    expect(switched.tankCode, 'K3');
    expect(switched.litresSold, 80);
    expect(switched.salesValue, 77000);
    expect(switched.openingReading, 150);
    expect(switched.isOpeningConfirmed, isTrue);
    expect(switched.label, 'North');
  });
  testWidgets(
      'any product and multiple groups have separate supplying tanks on mobile',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = StationAppState.instance;
    final sync = OfflineSyncService.instance;
    sync.stopPeriodicCheckForTesting();
    state.setCurrentUser(const UserProfile(
        id: 'm',
        displayName: 'Manager',
        fullName: 'Manager',
        role: UserRole.manager,
        stationName: 'Test'));
    state.tanks.clear();
    state.nozzles.clear();
    for (int i = 1; i <= 5; i++) {
      state.tanks.add(LiveTankStock(
          code: 'K$i',
          product: 'DPK',
          capacity: 10000,
          bookStock: 5000,
          physicalDip: 5000,
          lastDipTime: DateTime(2026),
          isInterlocked: true,
          supplyGroup: i <= 3 ? 'West' : 'East',
          isActiveSupply: i == 1 || i == 4));
    }
    state.nozzles.add(NozzleItem(
        id: 'meter1',
        nozzleNumber: 1,
        productName: 'DPK',
        tankCode: 'K1',
        openingReading: 100,
        pricePerLitre: 900));
    state.nozzles.add(NozzleItem(
        id: 'meter2',
        nozzleNumber: 2,
        productName: 'DPK',
        tankCode: 'K4',
        openingReading: 200,
        pricePerLitre: 900));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      state.clearSession();
      sync.stopPeriodicCheckForTesting();
    });
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: TankChangeoverDialog(state: state))));
    await tester.pumpAndSettle();
    expect(find.text('DPK'), findsOneWidget);
    expect(find.text('AGO (Automotive Gas Oil)'), findsNothing);
    // Group names are sorted. East starts with K4, independently of West's K1.
    expect(find.text('Tank K4 (Outgoing)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('switch-group-DPK-East')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('West').last);
    await tester.pumpAndSettle();
    expect(find.text('Tank K1 (Outgoing)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('switch-target-West-K2')));
    await tester.pumpAndSettle();
    expect(find.text('Tank K3'), findsOneWidget);
    expect(find.text('Tank K5'), findsNothing);
    await tester.tap(find.text('Tank K3'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: TankConnectionsDialog(state: state))));
    await tester.pumpAndSettle();
    expect(find.text('Tank connections'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    state.setCurrentUser(const UserProfile(
        id: 'a',
        displayName: 'Attendant',
        fullName: 'Attendant',
        role: UserRole.attendant,
        stationName: 'Test'));
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TankChangeoverDialog(state: state))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only authorised managers'), findsOneWidget);
    expect(find.text('Authorize & Apply Switch'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
