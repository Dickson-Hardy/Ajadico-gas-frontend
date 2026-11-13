import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Standard confirmation shown before unsaved work is thrown away.
///
/// Every workspace that can lose typed input uses this one dialog so the
/// wording, button order and destructive styling stay identical across the
/// app. Returns `true` only when the user explicitly discards.
Future<bool> confirmDiscardChanges(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Discard',
  String cancelLabel = 'Keep editing',
  double minimumButtonHeight = 48,
}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          style: TextButton.styleFrom(
            minimumSize: Size(0, minimumButtonHeight),
          ),
          child: Text(cancelLabel),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.bad,
            foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
            minimumSize: Size(0, minimumButtonHeight),
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return discard == true;
}
