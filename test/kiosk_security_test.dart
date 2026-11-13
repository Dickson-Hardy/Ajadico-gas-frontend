import 'package:ajadico_gas/core/security/kiosk_security_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('three failed PINs lock only the staff member that failed', () {
    final security = KioskSecurityManager.forTesting();

    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    expect(security.isActorLockedOut('attendant-a', stationId: 'branch-1'), isFalse);

    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    expect(security.isActorLockedOut('attendant-a', stationId: 'branch-1'), isTrue);
    expect(security.lockoutSecondsForActor('attendant-a', stationId: 'branch-1'),
        greaterThan(0));

    // A different staff member at the same branch is untouched.
    expect(security.isActorLockedOut('attendant-b', stationId: 'branch-1'), isFalse);
    // The same staff member at another branch is untouched.
    expect(security.isActorLockedOut('attendant-a', stationId: 'branch-2'), isFalse);
    // The shared tablet is not locked out by somebody else's typo.
    expect(security.isLockedOut, isFalse);
  });

  test('a successful PIN clears only that staff member counter', () {
    final security = KioskSecurityManager.forTesting();

    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-b', stationId: 'branch-1');
    security.recordSuccessfulPin(actorId: 'attendant-b', stationId: 'branch-1');

    expect(security.failedAttempts, 0);
    expect(security.isActorLockedOut('attendant-b', stationId: 'branch-1'), isFalse);

    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    expect(security.isActorLockedOut('attendant-a', stationId: 'branch-1'), isTrue);
  });

  test('a lockout and the audit trail survive an application restart', () async {
    final security = KioskSecurityManager.forTesting();
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    security.recordFailedPinAttempt(actorId: 'attendant-a', stationId: 'branch-1');
    await security.flushPersistence();

    final restarted = KioskSecurityManager.forTesting();
    await restarted.loadPersistedState();

    expect(restarted.isActorLockedOut('attendant-a', stationId: 'branch-1'), isTrue);
    expect(restarted.auditTrail, isNotEmpty);
    expect(
      restarted.auditTrail.any((entry) =>
          entry.type == SecurityEventType.bruteForceLockout &&
          entry.actorId == 'attendant-a'),
      isTrue,
    );
  });

  test('failures without an identified staff member lock the device', () {
    final security = KioskSecurityManager.forTesting();

    for (var attempt = 0; attempt < 3; attempt++) {
      security.recordFailedPinAttempt(actorId: '', stationId: 'branch-1');
    }

    expect(security.isLockedOut, isTrue);
    expect(security.lockoutSecondsRemaining, greaterThan(0));
  });
}
