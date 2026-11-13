import 'package:flutter/material.dart';

/// Shared presentation for existing screens. No permissions or business state.
class OperationalPageHeader extends StatelessWidget {
  const OperationalPageHeader(
      {super.key,
      required this.title,
      required this.description,
      this.eyebrow,
      this.trailing});
  final String title, description;
  final String? eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (eyebrow != null) ...[
        Text(eyebrow!,
            style: TextStyle(
                color: colors.primary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: .7)),
        const SizedBox(height: 10),
      ],
      Semantics(
          header: true,
          child: Text(title,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: MediaQuery.sizeOf(context).width < 600 ? 26 : 30,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.8))),
      const SizedBox(height: 10),
      Text(description,
          style: TextStyle(
              color: colors.onSurfaceVariant, fontSize: 14, height: 1.55)),
    ]);
    return Padding(
        padding: const EdgeInsets.only(bottom: 28),
        child: LayoutBuilder(builder: (context, constraints) {
          if (trailing == null) return text;
          if (constraints.maxWidth < 700)
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [text, const SizedBox(height: 16), trailing!]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: text),
            const SizedBox(width: 24),
            trailing!
          ]);
        }));
  }
}

class OperationalSection extends StatelessWidget {
  const OperationalSection(
      {super.key,
      required this.title,
      required this.child,
      this.description,
      this.trailing});
  final String title;
  final String? description;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding:
            EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 18 : 24),
        decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.outlineVariant),
            boxShadow: Theme.of(context).brightness == Brightness.dark
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ]),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Semantics(
                    header: true,
                    child: Text(title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700, fontSize: 20)))),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ]),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(description!,
                style: TextStyle(color: colors.onSurfaceVariant, height: 1.5))
          ],
          const SizedBox(height: 20),
          child,
        ]));
  }
}

class ShiftStageStrip extends StatelessWidget {
  const ShiftStageStrip({super.key, required this.stage});
  final int stage;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const labels = ['Opening readings', 'Shift in progress', 'Handover'];
    return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(
                labels.length,
                (index) => Expanded(
                        child: Column(children: [
                      Row(children: [
                        Expanded(
                            child: Divider(
                                color: index == 0
                                    ? Colors.transparent
                                    : colors.outlineVariant)),
                        Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: index <= stage
                                    ? colors.primary
                                    : colors.surface,
                                border: Border.all(
                                    color: index <= stage
                                        ? colors.primary
                                        : colors.outlineVariant)),
                            alignment: Alignment.center,
                            child: index < stage
                                ? Icon(Icons.check,
                                    size: 18, color: colors.onPrimary)
                                : Text('${index + 1}',
                                    style: TextStyle(
                                        color: index <= stage
                                            ? colors.onPrimary
                                            : colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w600))),
                        Expanded(
                            child: Divider(
                                color: index == labels.length - 1
                                    ? Colors.transparent
                                    : colors.outlineVariant)),
                      ]),
                      const SizedBox(height: 8),
                      Text(labels[index],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12,
                              color: index == stage
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant)),
                    ])))));
  }
}
