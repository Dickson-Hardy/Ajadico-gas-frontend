import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/models/credit_customer.dart';
import 'package:ajadico_gas/models/nozzle.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    OfflineSyncService.instance.stopPeriodicCheckForTesting();
    OfflineSyncService.instance.setConnectivityForTesting(false);
  });

  test('a slip photo is needed only for customers the director marked', () {
    final state = StationAppState.instance;
    state.switchStation(
        const Station(id: 'station-credit-slip', code: 'SLIP', name: 'Main'),
        refresh: false);
    state.creditCustomers
      ..clear()
      ..addAll(const [
        CreditCustomer(
            id: 'needs-slip',
            name: 'Fleet Ltd',
            outstanding: 0,
            lastRepayment: 'No repayment yet',
            dueDate: '30 days',
            status: CustomerCreditStatus.current),
        CreditCustomer(
            id: 'no-slip',
            name: 'Trusted Co',
            outstanding: 0,
            lastRepayment: 'No repayment yet',
            dueDate: '30 days',
            status: CustomerCreditStatus.current,
            requiresRequisitionSlip: false),
      ]);
    state.setCurrentUser(const UserProfile(
        id: 'attendant-slip',
        displayName: 'Attendant',
        fullName: 'Attendant',
        role: UserRole.attendant,
        stationId: 'station-credit-slip',
        stationName: 'Main'));
    state.setAssignedShiftForTesting(pumps: [
      NozzleItem(
          id: 'pump-slip-1',
          displayName: 'Pump 1 PMS',
          nozzleNumber: 1,
          productName: 'PMS',
          tankCode: 'T1',
          openingReading: 1000,
          pricePerLitre: 1000,
          isOpeningConfirmed: true),
    ]);

    expect(
        () => state.recordCreditSale(
            customerId: 'needs-slip',
            nozzleNumber: 1,
            litres: 10,
            vehiclePlate: 'LAG-123-AA',
            driverName: ''),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            contains('signed requisition slip'))));
    expect(
        state.creditCustomers.firstWhere((c) => c.id == 'needs-slip').outstanding,
        0);

    state.recordCreditSale(
        customerId: 'no-slip',
        nozzleNumber: 1,
        litres: 10,
        vehiclePlate: 'LAG-123-AA',
        driverName: '');
    final relaxed = state.creditCustomers.firstWhere((c) => c.id == 'no-slip');
    expect(relaxed.outstanding, 10000);
    expect(relaxed.requiresRequisitionSlip, isFalse);
  });
}
