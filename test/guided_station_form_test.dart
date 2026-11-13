import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/features/onboarding/company_setup_screen.dart';
import 'package:ajadico_gas/models/company_onboarding.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  testWidgets('station form keeps inputs, tank choice and unsaved-work guard',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sync = OfflineSyncService.instance;
    sync.stopPeriodicCheckForTesting();
    final state = StationAppState.instance;
    state.setCurrentUser(const UserProfile(
        id: 'fixture-director',
        displayName: 'Director',
        fullName: 'Test director',
        role: UserRole.director,
        stationName: ''));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1487, 1058);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      state.clearSession();
      sync.stopPeriodicCheckForTesting();
    });
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: CompanySetupScreen.forTesting(
            onContinue: () {},
            onSignOut: () {},
            statusLoader: () async => CompanyOnboarding.fromJson({
                  'workspace': {'company_name': 'Test'},
                  'policy_configured': true,
                }))));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add station'));
    await tester.pumpAndSettle();
    expect(find.text('Add your station'), findsWidgets);
    expect(find.text('Up next'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull, reason: 'desktop form');
    await tester.enterText(
        find.byKey(const ValueKey('station-name')), 'Main Station');
    await tester.enterText(
        find.byKey(const ValueKey('station-code')), 'bad code!');
    await tester.tap(find.byKey(const ValueKey('interlocked-tanks')));
    await tester.ensureVisible(find.text('Save station & continue'));
    await tester.tap(find.text('Save station & continue'));
    await tester.pumpAndSettle();
    expect(find.text('Use letters, numbers and hyphens.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('station-code')), 'MAIN');
    await tester.ensureVisible(find.text('Save station & continue'));
    await tester.tap(find.text('Save station & continue'));
    await tester.pumpAndSettle();
    expect(
        find.text('A verified director session is required.'), findsOneWidget);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('station-name')))
            .controller!
            .text,
        'Main Station');
    expect(tester.takeException(), isNull, reason: 'desktop after validation');
    for (final width in [390.0, 320.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Discard station details?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('station-name')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
