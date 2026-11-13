import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Semantic status tones that stay legible on the active theme.
///
/// The forecourt runs a dark "night mode" during shift work, so status colours
/// cannot be a single hard-coded value: the light and dark variants differ.
/// These helpers are the only place that decision is made.

Color semanticOk(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.darkOkInk
        : AppColors.ok;

Color semanticWarn(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.darkWarnInk
        : AppColors.warn;

Color semanticBad(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.darkBadInk
        : AppColors.bad;

Color semanticBank(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.darkBankInk
        : AppColors.bank;

Color semanticDraft(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? AppColors.darkDraftInk
        : AppColors.draft;
