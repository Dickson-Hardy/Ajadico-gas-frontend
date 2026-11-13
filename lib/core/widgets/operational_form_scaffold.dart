import 'package:flutter/material.dart';

/// Presentation only: the caller owns its form, permissions and save actions.
class OperationalFormScaffold extends StatelessWidget {
  const OperationalFormScaffold({
    super.key,
    required this.appBar,
    required this.body,
    this.bottomNavigationBar,
    required this.stationName,
    required this.taskTitle,
    required this.guidance,
  });

  final PreferredSizeWidget appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final String stationName, taskTitle;
  final List<String> guidance;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: appBar,
      body: LayoutBuilder(builder: (context, constraints) {
        final mobileHelp = Material(
          color: colors.surfaceContainerLow,
          child: ExpansionTile(
            key: PageStorageKey('help-$taskTitle'),
            leading: Icon(Icons.help_outline, size: 20, color: colors.primary),
            title: const Text('How to complete this',
                style: TextStyle(fontSize: 14)),
            tilePadding: const EdgeInsets.symmetric(horizontal: 20),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            children: [
              ConstrainedBox(
                constraints:
                    BoxConstraints(maxHeight: constraints.maxHeight * .25),
                child: SingleChildScrollView(
                  key: PageStorageKey('help-scroll-$taskTitle'),
                  child: _guidance(context),
                ),
              )
            ],
          ),
        );

        return Column(children: [
          mobileHelp,
          Expanded(child: body),
          if (bottomNavigationBar != null) bottomNavigationBar!,
        ]);
      }),
    );
  }

  Widget _guidance(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < guidance.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 26,
                child: Text('${i + 1}.',
                    style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                        height: 1.5))),
            Expanded(
                child: Text(guidance[i],
                    style: TextStyle(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                        fontSize: 14))),
          ]),
        ),
    ]);
  }
}
