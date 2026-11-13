import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ajadico_gas/core/widgets/workspace_app_bar.dart';
import 'package:ajadico_gas/core/widgets/operations_workspace.dart';

Widget page({VoidCallback? onBack}) => Builder(
    builder: (context) => Scaffold(
        appBar: WorkspaceAppBar(
            context: context,
            title: const Text('Page'),
            leading: IconButton(
                tooltip: 'Back',
                onPressed: onBack ?? () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back))),
        body: const Text('Content')));

Widget workspace(Widget child) => OperationsWorkspace(
        destinations: const [
          WorkspaceDestination(
              id: 'home', label: 'Home', icon: Icons.home, group: 'Overview')
        ],
        selectedId: 'home',
        onSelect: (_) {},
        userName: 'User',
        roleLabel: 'Admin',
        stationName: 'Main',
        onSignOut: () {},
        status: const Text('Connected'),
        child: child);

void main() {
  testWidgets('a root page has no redundant Back icon or leading slot',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: page()));
    expect(find.byTooltip('Back'), findsNothing);
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.leading, isNull);
    expect(bar.automaticallyImplyLeading, isFalse);
  });
  testWidgets(
      'workspace navigation owns the root page even inside a host route',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: FilledButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                            builder: (_) => workspace(page()))),
                    child: const Text('Open workspace'))))));
    await tester.tap(find.text('Open workspace'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
  });
  testWidgets('a separately pushed form retains its real Back action',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: workspace(Builder(
            builder: (context) => Scaffold(
                body: FilledButton(
                    onPressed: () => Navigator.push(context,
                        MaterialPageRoute<void>(builder: (_) => page())),
                    child: const Text('Open form')))))));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Open form'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
  });
}
