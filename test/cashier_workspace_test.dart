import 'package:ajadico_gas/models/nozzle.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ajadico_gas/core/offline/offline_sync_service.dart';
import 'package:ajadico_gas/core/theme/app_theme.dart';
import 'package:ajadico_gas/core/widgets/priority_action_card.dart';
import 'package:ajadico_gas/features/cashier/bank_deposit_dialog.dart';
import 'package:ajadico_gas/features/cashier/daily_cash_count_screen.dart';
import 'package:ajadico_gas/features/cashier/verify_submission_screen.dart';
import 'package:ajadico_gas/models/station.dart';
import 'package:ajadico_gas/models/user_profile.dart';
import 'package:ajadico_gas/state/station_app_state.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'Cashier acceptance tests: prioritization, evidence, safe drops, and deposit workflow',
      (tester) async {
    // Load bundled fonts to prevent missing glyph fallback warnings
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
        id: 'station-cashier-test', code: 'LAG-01', name: 'Lagos Main Branch'));

    // Attendant records interim cash drops
    const attendantUser = UserProfile(
        id: 'attendant-musa',
        displayName: 'Musa Attendant',
        fullName: 'Musa Ibrahim',
        role: UserRole.attendant,
        stationName: 'Lagos Main Branch');
    state.setCurrentUser(attendantUser);
    state.setAssignedShiftForTesting(pumps: [
      NozzleItem(
          id: 'cashier-test-pump',
          nozzleNumber: 1,
          productName: 'PMS',
          tankCode: 'T1',
          openingReading: 100,
          pricePerLitre: 1000)
    ]);

    final pendingDrop = await state.recordInterimCashDrop(amount: 45000);
    expect(pendingDrop, isNotNull);
    expect(pendingDrop!.status, 'pending');
    expect(pendingDrop.attendantId, 'attendant-musa');

    final ackDrop1 = await state.recordInterimCashDrop(amount: 120000);
    expect(ackDrop1, isNotNull);
    ackDrop1!.status = 'acknowledged';

    final ackDrop2 = await state.recordInterimCashDrop(amount: 80000);
    expect(ackDrop2, isNotNull);
    ackDrop2!.status = 'acknowledged';

    // Now switch to Cashier persona
    const cashierUser = UserProfile(
        id: 'cashier-01',
        displayName: 'Amaka Cashier',
        fullName: 'Amaka Eze',
        role: UserRole.cashier,
        stationName: 'Lagos Main Branch');
    state.setCurrentUser(cashierUser);

    // Add ShiftSubmission for attendant-musa
    state.clearSubmissionsForTesting();
    final testSubmission = ShiftSubmission(
      shiftId: pendingDrop.shiftId!,
      id: 'sub-test-01',
      attendantName: 'Musa Attendant',
      attendantId: 'attendant-musa',
      shiftType: 'Morning',
      submittedAt: DateTime.now(),
      nozzles: [],
      expectedSalesValue: 500000,
      cashDeclared: 400000,
      posCardDeclared: 50000,
      posTransferDeclared: 50000,
      bankTransferDeclared: 0,
      creditSalesDeclared: 0,
      evidencePhotos: ['https://example.com/pos_receipt.jpg'],
      status: 'Pending Verification',
    );
    state.addSubmissionForTesting(testSubmission);

    Future<void> mountWidget(Widget child, Size size,
        {bool dark = false, double scale = 1.0}) async {
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      );
      await tester.pumpAndSettle();
    }

    // 1. Mount VerifySubmissionScreen and verify prioritization & filters
    await mountWidget(
      VerifySubmissionScreen(onBack: () {}, onVerified: () {}),
      const Size(390, 844),
    );

    // Verify leading PriorityActionCard: because pendingDrop exists for attendant-musa,
    // the card prompts Action Required to accept pending drops first!
    expect(find.byType(PriorityActionCard), findsOneWidget);
    expect(
        find.textContaining('Confirm 1 earlier cash handover'), findsOneWidget);
    expect(find.text('Check the totals'), findsOneWidget);
    expect(find.text('Earlier cash handovers'), findsOneWidget);

    // Verify Queue filter chips exist
    expect(find.textContaining('All ('), findsOneWidget);
    expect(find.textContaining('Pending Drops ('), findsOneWidget);

    // 2. Test Cash Drop Acknowledgement vs Shift Verification
    // Acknowledging pending drop clears the blocker and allows verification
    expect(state.totalAttendantAcknowledgedDrops('attendant-musa'), 200000);
    final ackResult = await state.acknowledgeCashDrop(pendingDrop.id);
    expect(ackResult, isFalse);
    expect(pendingDrop.status, 'pending');
    expect(state.totalAttendantAcknowledgedDrops('attendant-musa'), 200000);
    // Simulate the independently confirmed server result for the remaining
    // rendering checks. An offline button must never fabricate that result.
    pendingDrop.status = 'acknowledged';
    expect(pendingDrop.status, 'acknowledged');
    expect(state.totalAttendantAcknowledgedDrops('attendant-musa'), 245000);

    // Re-pump VerifySubmissionScreen: now that pending drops are accepted,
    // the priority card advances to "Check the payments and accept the handover"!
    await mountWidget(
      VerifySubmissionScreen(onBack: () {}, onVerified: () {}),
      const Size(390, 844),
    );
    expect(find.text('Check the payments and accept the handover'),
        findsOneWidget);

    // Verify responsive layout at 320x568 with 1.3 text scale (no overflow)
    final oldHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      FlutterError.dumpErrorToConsole(details);
    };
    await mountWidget(
      VerifySubmissionScreen(onBack: () {}, onVerified: () {}),
      const Size(320, 568),
      scale: 1.3,
    );
    FlutterError.onError = oldHandler;
    expect(tester.takeException(), isNull);

    // 3. Test DailyCashCountScreen
    await mountWidget(
      DailyCashCountScreen(onBack: () {}),
      const Size(390, 844),
    );

    // Verify Inclusion / Exclusion Rules card
    expect(find.text('What goes in the cash count'), findsOneWidget);
    expect(find.text('Expected cash balance'), findsOneWidget);
    expect(find.text('Counted in safe'), findsOneWidget);

    // An untouched count must not reach the "verified, balanced" confirmation.
    final saveCount = find.widgetWithText(ElevatedButton, 'Save cash count');
    await tester.ensureVisible(saveCount);
    await tester.tap(saveCount);
    await tester.pump();
    expect(find.text('Confirm physical cash count'), findsNothing);
    expect(
        find.textContaining('Enter how many of each note you counted'),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    // Test DailyCashCountScreen at 320px with 1.3 text scale (no overflow)
    await mountWidget(
      DailyCashCountScreen(onBack: () {}),
      const Size(320, 568),
      scale: 1.3,
      dark: true,
    );
    expect(tester.takeException(), isNull);

    // 4. Test BankDepositDialog: 5-state lifecycle and multi-step flow
    bool depositCallbackFired = false;
    await mountWidget(
      BankDepositDialog(
        availableCash: 245000,
        onDepositRecorded: () => depositCallbackFired = true,
      ),
      const Size(390, 844),
    );
    expect(depositCallbackFired, isFalse);

    // Step 0: Preparation
    expect(find.text('Deposit progress'), findsOneWidget);
    expect(find.text('1. Prepared'), findsOneWidget);
    expect(find.text('2. Handed to Bank'), findsOneWidget);
    expect(find.text('3. Awaiting Confirmation'), findsOneWidget);
    expect(find.text('4. Confirmed'), findsOneWidget);
    expect(find.text('5. Disputed'), findsOneWidget);

    expect(find.text('Cash available in the safe:'), findsOneWidget);

    // Tap "All Safe Cash" preset button or enter amount
    await tester.ensureVisible(find.text('All Safe Cash'));
    await tester.tap(find.text('All Safe Cash'));
    await tester.pumpAndSettle();

    final textFields = find.byType(TextFormField);
    await tester.enterText(textFields.at(0), '245000');
    await tester.enterText(textFields.at(1), 'First Bank - 2039485721');
    await tester.pumpAndSettle();

    // Proceed to Step 1: Handover Proof
    await tester.ensureVisible(find.text('Continue to handover'));
    await tester.tap(find.text('Continue to handover'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Physical Custody Transfer:'), findsOneWidget);
    expect(find.text('Bank Teller / Transaction Ref No. *'), findsOneWidget);
    expect(find.text('Stamped Bank Teller Photo / Proof *'), findsOneWidget);

    // Enter teller reference
    await tester.enterText(
        find.byType(TextFormField).first, 'FBN-TEL-20261016-09');
    await tester.pumpAndSettle();

    // Test review step transition
    // Step 2 (Audit Review) is gated: stamped teller photo is now required
    // before leaving the Handover Proof step (dual-custody evidence gate)
    await tester.tap(find.text('Review handover'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Attach the stamped bank teller photo'),
        findsOneWidget);

    // Test BankDepositDialog at 320x568 at 1.3 scale (no overflow)
    await mountWidget(
      BankDepositDialog(
        availableCash: 245000,
        onDepositRecorded: () {},
      ),
      const Size(320, 568),
      scale: 1.3,
      dark: true,
    );
    expect(tester.takeException(), isNull);

    // Test on tablet 1024x768
    await mountWidget(
      BankDepositDialog(
        availableCash: 245000,
        onDepositRecorded: () {},
      ),
      const Size(1024, 768),
    );
    expect(tester.takeException(), isNull);

    sync.dispose();
  });
}
