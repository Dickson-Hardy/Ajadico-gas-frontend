import 'package:flutter/material.dart';
import '../network/supabase_repository.dart';
import '../security/kiosk_security_manager.dart';
import '../../features/auth/management_credentials.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../theme/app_spacing.dart';

Future<void> showManagementUnlockDialog(BuildContext context,
        {VoidCallback? onUnlocked}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManagementUnlock(onUnlocked: onUnlocked),
    );

class _ManagementUnlock extends StatefulWidget {
  const _ManagementUnlock({this.onUnlocked});
  final VoidCallback? onUnlocked;
  @override
  State<_ManagementUnlock> createState() => _ManagementUnlockState();
}

class _ManagementUnlockState extends State<_ManagementUnlock> {
  final email = TextEditingController();
  final password = TextEditingController();
  SupabaseRepository? verifier;
  String? error;
  bool busy = false;
  final stationId = StationAppState.instance.currentStationId;

  @override
  void dispose() {
    verifier?.closeSessionSnapshot();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> verify() async {
    if (busy) return;
    if (!ManagementCredentials.validEmail(email.text) ||
        password.text.isEmpty) {
      setState(() => error = 'Enter your management email and password.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // A separate client, so the attendant's sign-in on this tablet is kept.
      verifier ??= SupabaseRepository.instance.managementVerifier();
      final user = await verifier!.signInManagementWithPassword(
          email: email.text, password: password.text);
      await verifier!.endAuthenticatedSession();
      if (!mounted) return;
      if (StationAppState.instance.currentStationId != stationId ||
          (user.role != UserRole.director && user.stationId != stationId)) {
        throw StateError('Management must belong to this station.');
      }
      KioskSecurityManager.instance.unlockAfterManagerVerification(
          managerId: user.id, stationId: stationId);
      Navigator.pop(context);
      widget.onUnlocked?.call();
    } catch (_) {
      if (mounted) {
        password.clear();
        setState(() => error =
            'Unable to verify this station’s management account. Check the email, password and connection. Lockout remains active.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('Management unlock'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'An active manager for this station or a director must sign in to unlock. This does not sign them into the attendant workspace.'),
            const SizedBox(height: AppSpacing.md),
            TextField(
                controller: email,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration:
                    const InputDecoration(labelText: 'Management email')),
            const SizedBox(height: AppSpacing.sm),
            TextField(
                controller: password,
                enabled: !busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Password'),
                onSubmitted: (_) => verify()),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ])),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: busy ? null : verify,
                child: Text(busy ? 'Verifying…' : 'Verify and unlock')),
          ],
        ),
      );
}
