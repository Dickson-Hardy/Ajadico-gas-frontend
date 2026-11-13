import 'package:flutter/material.dart';
import '../theme/app_spacing.dart';

/// Shared "you do not have access to this workspace" screen.
///
/// Every director-only workspace in the app shows the same lock state, so the
/// layout lives here once instead of being hand-copied per screen.
class RestrictedAccessView extends StatelessWidget {
  /// Title shown in the app bar.
  final String title;

  /// Optional explanation of what the workspace is reserved for.
  final String? message;

  /// Invoked by the app-bar and body back controls.
  final VoidCallback? onBack;

  const RestrictedAccessView({
    super.key,
    required this.title,
    this.message,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: onBack,
        ),
        title: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline, size: 64, color: scheme.onSurfaceVariant),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Restricted — director access required',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
