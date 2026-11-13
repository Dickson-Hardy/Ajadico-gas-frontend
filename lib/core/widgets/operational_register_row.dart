import 'package:flutter/material.dart';
import 'status_chip.dart';

/// A compact financial record: identity, amount and decision stay visible.
/// Supporting evidence and history remain available without filling the queue.
class OperationalRegisterRow extends StatelessWidget {
  const OperationalRegisterRow(
      {super.key,
      required this.title,
      required this.subtitle,
      required this.amount,
      required this.status,
      required this.tone,
      required this.details,
      this.action,
      this.contextLine});
  final String title, subtitle, amount, status;
  final String? contextLine;
  final ChipType tone;
  final List<Widget> details;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LayoutBuilder(
              builder: (context, c) =>
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(title,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          Text(subtitle,
                              style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 13,
                                  height: 1.45)),
                        ])),
                    const SizedBox(width: 16),
                    ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: c.maxWidth * .45),
                        child: Text(amount,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                fontSize: c.maxWidth < 500 ? 20 : 23,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.5,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                  ])),
          const SizedBox(height: 14),
          Wrap(
              spacing: 16,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusChip(label: status, type: tone),
                if (contextLine != null)
                  Text(contextLine!,
                      style: TextStyle(
                          fontSize: 13, color: colors.onSurfaceVariant)),
                if (action != null) action!,
              ]),
          if (details.isNotEmpty)
            Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  title: Text('Details',
                      style: TextStyle(
                          fontSize: 13,
                          color: colors.primary,
                          fontWeight: FontWeight.w600)),
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  children: [
                    Align(
                        alignment: Alignment.centerLeft,
                        child: DefaultTextStyle(
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.65,
                                color: colors.onSurfaceVariant),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: details)))
                  ],
                )),
        ]));
  }
}
