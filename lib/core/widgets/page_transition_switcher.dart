import 'package:flutter/material.dart';

/// Wraps view switches with subtle, 60fps fade-and-slide page transitions
/// calibrated with Emil Kowalski's custom ease-out curve.
class PageTransitionSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const PageTransitionSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 180),
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
      switchOutCurve: const Cubic(0.23, 1.0, 0.32, 1.0),
      transitionBuilder: (child, animation) {
        final slideAnimation = Tween<Offset>(
          begin: const Offset(0.0, 0.015), // Subtle 1.5% vertical offset
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
        ));

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: slideAnimation,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
