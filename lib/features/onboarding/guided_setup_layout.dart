import 'package:flutter/material.dart';
import '../../core/widgets/ajadico_logo.dart';

const guidedSetupTitles = [
  'Business',
  'Approval rules',
  'Station details',
  'Forecourt & opening values',
  'People',
  'Station sign-in',
  'Review',
];
const guidedSetupDescriptions = [
  'Company details',
  'Who approves each task',
  'Add your station',
  'Tanks, pumps, meters and prices',
  'Add your team',
  'Help your team sign in',
  'Check and continue',
];

/// Shared presentation only; each existing screen owns its persistence and guards.
class GuidedSetupLayout extends StatelessWidget {
  const GuidedSetupLayout(
      {super.key,
      required this.step,
      required this.content,
      required this.onSelectStep,
      required this.actions,
      this.completed = const [],
      this.upNext,
      this.initials = 'A'});
  final int step;
  final Widget content;
  final ValueChanged<int>? onSelectStep;
  final List<bool> completed;
  final List<Widget> actions;
  final Widget? upNext;
  final String initials;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pale = dark ? const Color(0xFF18322F) : const Color(0xFFF1F7F5);
    Widget rail() => Material(
        color: pale,
        child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 30, 20, 28),
            children: [
              Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: AjadicoLogo.horizontal(
                          size: 34, textColor: colors.primary))),
              const SizedBox(height: 66),
              const Padding(
                  padding: EdgeInsets.only(left: 12, bottom: 22),
                  child: Text('Guided setup',
                      style: TextStyle(
                          fontSize: 23, fontWeight: FontWeight.w600))),
              for (int i = 0; i < guidedSetupTitles.length; i++)
                Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                        key: ValueKey('setup-step-$i'),
                        selected: i == step,
                        selectedTileColor:
                            colors.primary.withValues(alpha: .09),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == step || (i < completed.length && completed[i])
                                    ? colors.primary
                                    : colors.surface,
                                border: Border.all(
                                    color: i == step
                                        ? colors.primary
                                        : colors.outlineVariant)),
                            alignment: Alignment.center,
                            child: i < completed.length && completed[i] && i != step
                                ? Icon(Icons.check,
                                    color: colors.onPrimary, size: 20)
                                : Text('${i + 1}',
                                    style: TextStyle(
                                        fontSize: 15,
                                        color: i == step ? colors.onPrimary : colors.onSurface))),
                        title: Text(guidedSetupTitles[i], style: TextStyle(fontSize: 16, fontWeight: i == step ? FontWeight.w700 : FontWeight.w500)),
                        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(guidedSetupDescriptions[i], style: const TextStyle(fontSize: 13))),
                        onTap: onSelectStep == null ? null : () => onSelectStep!(i))),
            ]));
    return Scaffold(
        backgroundColor: colors.surface,
        body: SafeArea(child: LayoutBuilder(builder: (context, viewport) {
          final desktop = viewport.maxWidth >= 1000;
          final showAside = viewport.maxWidth >= 1280 && upNext != null;
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (desktop) SizedBox(width: 300, child: rail()),
            Expanded(
                child: Column(children: [
              SizedBox(
                  height: 80,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            ...actions,
                            const SizedBox(width: 12),
                            CircleAvatar(
                                radius: 21,
                                backgroundColor: pale,
                                foregroundColor: colors.primary,
                                child: Text(initials)),
                          ]))),
              Expanded(
                  child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(desktop ? 50 : 20,
                          desktop ? 40 : 8, desktop ? 40 : 20, 36),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!desktop) ...[
                              DropdownButtonFormField<int>(
                                  key: ValueKey('setup-step-selector-$step'),
                                  initialValue: step,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                      labelText: 'Setup steps'),
                                  items: List.generate(
                                      guidedSetupTitles.length,
                                      (i) => DropdownMenuItem(
                                          value: i,
                                          child: Text(
                                              '${i + 1}. ${guidedSetupTitles[i]}'))),
                                  onChanged: onSelectStep == null
                                      ? null
                                      : (i) {
                                          if (i != null) onSelectStep!(i);
                                        }),
                              const SizedBox(height: 28),
                            ],
                            Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: content),
                                  if (showAside) ...[
                                    const SizedBox(width: 46),
                                    Container(
                                        width: 1,
                                        height: 780,
                                        color: colors.outlineVariant),
                                    const SizedBox(width: 34),
                                    SizedBox(width: 300, child: upNext),
                                  ],
                                ]),
                            if (!showAside && upNext != null) ...[
                              const SizedBox(height: 40),
                              const Divider(),
                              const SizedBox(height: 20),
                              upNext!,
                            ],
                          ]))),
            ])),
          ]);
        })));
  }
}

class StationSetupNext extends StatelessWidget {
  const StationSetupNext({super.key});
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
            padding: EdgeInsets.only(top: 10, bottom: 28),
            child: Text('Up next',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
        for (final item in const [
          (
            '4',
            'Connect tanks and nozzles',
            'Set up your tanks, pumps and nozzles for this station.'
          ),
          (
            '4',
            'Record opening stock and meters',
            'Enter starting stock, initial meter readings and selling prices.'
          ),
          (
            '5',
            'Add your team',
            'Assign staff to this station and set their responsibilities.'
          ),
        ])
          Padding(
              padding: const EdgeInsets.only(bottom: 36),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                    radius: 18,
                    backgroundColor:
                        Theme.of(context).colorScheme.surfaceContainerLow,
                    child: Text(item.$1, style: const TextStyle(fontSize: 14))),
                const SizedBox(width: 20),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(item.$2,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Text(item.$3,
                          style: TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                    ])),
              ])),
      ]);
}
