import 'package:flutter/material.dart';

/// Central spacing and radius tokens for Ajadico Energy.
///
/// The workspace historically used a de-facto 4pt grid (4 / 8 / 12 / 14 / 16 /
/// 20 / 24 / 32) with hard-coded `EdgeInsets` in almost every screen. These
/// tokens capture that scale so new code (and the shared widget library) can
/// reference named values instead of repeating magic numbers.
class AppSpacing {
  const AppSpacing._();

  /// Hairline gaps: icon-to-label, chip internals.
  static const double xxs = 4;

  /// Tight gaps between related elements (chips, inline controls).
  static const double xs = 8;

  /// Default gap between a label and its value, or two inline actions.
  static const double sm = 12;

  /// Default content padding for cards and list sections.
  static const double md = 16;

  /// Padding for workspace panels and metric tiles.
  static const double lg = 20;

  /// Section spacing between major blocks.
  static const double xl = 24;

  /// Page-level separation between major regions.
  static const double xxl = 32;

  /// Standard padding around a form field or a card body.
  static const EdgeInsets padding = EdgeInsets.all(md);

  /// Padding used by workspace panels.
  static const EdgeInsets panelPadding = EdgeInsets.all(lg);

  /// Padding used by dialogs.
  static const EdgeInsets dialogPadding = EdgeInsets.all(xl);
}

/// Corner radii used across the workspace.
class AppRadii {
  const AppRadii._();

  /// Inputs, buttons and chips.
  static const double control = 6;

  /// Small badges and tags.
  static const double badge = 4;

  /// Cards and workspace sections.
  static const double card = 8;

  /// Dialogs and sheets.
  static const double dialog = 10;

  /// Fully rounded pills.
  static const double pill = 999;

  static BorderRadius get controlRadius => BorderRadius.circular(control);
  static BorderRadius get badgeRadius => BorderRadius.circular(badge);
  static BorderRadius get cardRadius => BorderRadius.circular(card);
  static BorderRadius get dialogRadius => BorderRadius.circular(dialog);
}
