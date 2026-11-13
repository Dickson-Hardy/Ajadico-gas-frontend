import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/web/pwa_install.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/constants/app_colors.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/security/kiosk_security_manager.dart';
import '../../core/widgets/ajadico_logo.dart';
import '../../core/widgets/tactile_bounce.dart';
import '../../core/widgets/management_unlock_dialog.dart';
import '../../models/station.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import 'device_mode_preferences.dart';
import 'management_credentials.dart';
import '../../core/theme/app_spacing.dart';

/// Role-labelled sign-in methods, remembered on this device.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onLoginSuccess});
  final void Function(UserProfile user) onLoginSuccess;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _preferences = DeviceModePreferences();
  final _state = StationAppState.instance;
  final _security = KioskSecurityManager.instance;
  final _identity = TextEditingController();
  final _pin = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _identityFocus = FocusNode();
  final _pinFocus = FocusNode();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _usePassword = true;
  bool _obscurePassword = true;
  bool _loading = true;
  bool _busy = false;
  bool _obscure = true;
  bool _submitted = false;
  DeviceMode? _selection;
  String? _selectedStationId;
  String? _error;
  String? _codeEmail;
  DateTime? _resendAfter;

  bool get _stationMode => _preferences.mode == DeviceMode.station;
  bool get _settingUp => _preferences.mode == null;

  /// "14 minutes 30 seconds" style countdown for a lockout message.

  @override
  void initState() {
    super.initState();
    _state.addListener(_refresh);
    _security.addListener(_refresh);
    _loadMode();
  }

  Future<void> _loadMode() async {
    try {
      await _preferences.load();
      if (!mounted) return;
      _selection = _preferences.mode;
      _selectedStationId = _preferences.stationId;
      _applyStationContext();
    } catch (_) {
      if (mounted)
        _error =
            'Could not load sign-in settings. Choose a method to continue.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Station? get _boundStation {
    final id = _selectedStationId;
    for (final station in _state.stations) {
      if (station.id == id) return station;
    }
    return null;
  }

  void _applyStationContext() {
    if (_preferences.mode != DeviceMode.station) return;
    final branch = _boundStation;
    if (branch != null &&
        _state.currentStationId != branch.id &&
        !_state.isSyncingWithRemote) {
      // Signed-out selection only establishes context; load private data after login.
      _state.switchStation(branch, refresh: false);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _state.removeListener(_refresh);
    _security.removeListener(_refresh);
    _identity.dispose();
    _pin.dispose();
    _identityFocus.dispose();
    _pinFocus.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _saveMode() async {
    if (_busy || _selection == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _preferences.save(_selection!, stationId: _selectedStationId);
      if (!mounted) return;
      _form.currentState?.reset();
      _identity.clear();
      _pin.clear();
      _password.clear();
      _codeEmail = null;
      _obscurePassword = true;
      _obscure = true;
      _submitted = false;
      _applyStationContext();
      FocusManager.instance.primaryFocus?.unfocus();
    } catch (_) {
      if (mounted)
        setState(
            () => _error = 'Could not save this sign-in method. Please retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchMethod(DeviceMode mode) async {
    if (_busy) return;
    _selection = mode;
    await _saveMode();
  }

  Future<void> _selectStation(String? stationId) async {
    if (_busy || stationId == null) return;
    final previous = _selectedStationId;
    setState(() {
      _busy = true;
      _identity.clear();
      _pin.clear();
      _error = null;
      _submitted = false;
    });
    try {
      await _preferences.save(DeviceMode.station, stationId: stationId);
      _selectedStationId = stationId;
      _applyStationContext();
    } catch (_) {
      _selectedStationId = previous;
      _error = 'Could not save the selected station. Please retry.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    if (!_stationMode) {
      await _managementSignIn();
      return;
    }
    if (_busy || _security.isLockedOut || _settingUp) return;
    setState(() => _submitted = true);
    if (!(_form.currentState?.validate() ?? false)) return;
    final station = _boundStation;
    final repo = SupabaseRepository.instance;
    _applyStationContext();
    if (station != null && _state.currentStationId != station.id) {
      setState(() => _error =
          'Station data is refreshing. Please wait, then sign in again.');
      return;
    }
    if (station == null ||
        !repo.isConnected ||
        repo.configurationError != null) {
      setState(() => _error =
          'Select an active station and connect to the sign-in service.');
      return;
    }
    final identifier = _identity.text.trim();
    if (_security.isActorLockedOut(identifier.toLowerCase(),
        stationId: station.id)) {
      setState(() =>
          _error = 'This account is temporarily locked. Try again later.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await repo.signInTablet(
          stationId: station.id, identifier: identifier, pin: _pin.text);
      await _state.prepareAuthenticatedShift(user);
      _pin.clear();
      if (!mounted) {
        await repo.endAuthenticatedSession();
        return;
      }
      _security.recordSuccessfulPin(
          actorId: identifier.toLowerCase(), stationId: station.id);
      widget.onLoginSuccess(user);
    } on InvalidTabletPin {
      _security.recordFailedPinAttempt(
          actorId: identifier.toLowerCase(), stationId: station.id);
      if (mounted)
        setState(() => _error =
            'Identity or PIN not accepted for this station. Check the selected station and your staff details, or try again after the account lockout.');
    } catch (_) {
      await repo.endAuthenticatedSession();
      if (mounted)
        setState(() => _error =
            'Staff sign-in service unavailable. Connect and try again.');
    } finally {
      _pin.clear();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _managementSignIn() async {
    if (_busy || _settingUp) return;
    setState(() => _submitted = true);
    if (!(_form.currentState?.validate() ?? false)) return;
    final repo = SupabaseRepository.instance;
    if (!repo.isConnected || repo.configurationError != null) {
      setState(() => _error = 'Connect to the configured service to sign in.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_usePassword) {
        final email = _identity.text.trim().toLowerCase();
        final password = _password.text;
        final user = await repo.signInManagementWithPassword(
          email: email,
          password: password,
        );
        _password.clear();
        if (!mounted) {
          await repo.endAuthenticatedSession();
          return;
        }
        if (user.role == UserRole.manager) {
          final stations = _state.stations.where((s) => s.id == user.stationId);
          if (stations.isEmpty || _state.isSyncingWithRemote) {
            await repo.endAuthenticatedSession();
            throw StateError('Station assignment unavailable.');
          }
          _state.switchStation(stations.first);
        }
        widget.onLoginSuccess(user);
      } else {
        if (_codeEmail == null) {
          if (_resendAfter != null && DateTime.now().isBefore(_resendAfter!)) {
            setState(() => _error =
                'Please wait one minute before requesting another code.');
            return;
          }
          final email = _identity.text.trim().toLowerCase();
          await repo.requestManagementCode(email);
          if (!mounted) return;
          setState(() {
            _codeEmail = email;
            _resendAfter = DateTime.now().add(const Duration(minutes: 1));
            _submitted = false;
            _pin.clear();
          });
          _pinFocus.requestFocus();
        } else {
          final user = await repo.verifyManagementCode(_codeEmail!, _pin.text);
          _pin.clear();
          if (!mounted) {
            await repo.endAuthenticatedSession();
            return;
          }
          if (user.role == UserRole.manager) {
            final stations =
                _state.stations.where((s) => s.id == user.stationId);
            if (stations.isEmpty || _state.isSyncingWithRemote) {
              await repo.endAuthenticatedSession();
              throw StateError('Station assignment unavailable.');
            }
            _state.switchStation(stations.first);
          }
          widget.onLoginSuccess(user);
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        final msg = e.message.toLowerCase();
        if (msg.contains('invalid login credentials') ||
            msg.contains('invalid credentials')) {
          setState(() => _error =
              'Invalid email or password. Please verify your credentials or sign in with an email code.');
        } else {
          setState(() => _error = e.message);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = _usePassword
            ? 'Could not sign in with password. Check your credentials or sign in with an email code.'
            : (_codeEmail == null
                ? 'Could not request a code. Check your connection or ask your administrator to confirm your invitation.'
                : 'Could not sign in. Check the code, or ask your administrator to confirm your verified account and station assignment.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _editPin(String key) {
    if (_busy || _security.isLockedOut) return;
    var value = _pin.text;
    if (key == 'Clear') {
      value = '';
    } else if (key == 'Backspace') {
      if (value.isNotEmpty) value = value.substring(0, value.length - 1);
    } else if (value.length < 8) {
      value += key;
    }
    _pin.value = TextEditingValue(
        text: value, selection: TextSelection.collapsed(offset: value.length));
    setState(() => _error = null);
  }

  void _accessHelp() {
    showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              title: const Text('Need access help?'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Text(_stationMode
                    ? 'Attendants, cashiers and managers use their registered name, staff ID or phone number and PIN at their assigned station. Ask your administrator to check your account or reset your PIN. Directors use Email code.'
                    : 'Managers and directors can use an invited email linked to their active account. Cashiers and attendants use Staff PIN. Managers can also use Staff PIN at their assigned station. There is no default password or master PIN.'),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'))
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, constraints) {
                final isLarge = constraints.maxWidth >= 600;
                final isWideDesktop = constraints.maxWidth >= 880;
                final useTwoColumnStation =
                    !_settingUp && _stationMode && isWideDesktop;
                final horizontal = isLarge ? 32.0 : 20.0;
                Widget cardContent = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AjadicoLogo.horizontal(
                              size: 30,
                              showSubtitle: false,
                              textColor: colors.onSurface,
                            ),
                          ),
                        ),
                        if (kIsWeb)
                          TextButton.icon(
                            onPressed: installWebApp,
                            icon: const Icon(Icons.install_mobile, size: 16),
                            label: const Text('Install app'),
                          ),
                      ],
                    ),
                    SizedBox(
                      height: _settingUp
                          ? 28
                          : (useTwoColumnStation ? 16 : (_stationMode ? 16 : 24)),
                    ),
                    if (_settingUp)
                      _deviceSetup()
                    else
                      _loginForm(twoColumn: useTwoColumnStation),
                  ],
                );

                if (isLarge) {
                  cardContent = Container(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.outlineVariant, width: 1),
                      boxShadow: isDark
                          ? null
                          : [
                              BoxShadow(
                                color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: useTwoColumnStation ? 32 : 40,
                      vertical: useTwoColumnStation ? 24 : 32,
                    ),
                    child: cardContent,
                  );
                }

                return Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: useTwoColumnStation ? 820 : 520,
                    ),
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.symmetric(
                        horizontal: isLarge ? 24 : horizontal,
                        vertical: isLarge ? 20 : 20,
                      ),
                      child: cardContent,
                    ),
                  ),
                );
              }),
      ),
    );
  }

  Widget _heading(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
              header: true,
              child: Text(title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      letterSpacing: -0.5))),
          const SizedBox(height: 10),
          Text(subtitle,
              style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      );

  Widget _deviceSetup() {
    final stations = _state.stations;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _heading('Choose a sign-in method',
          'Use your existing staff account. You can switch methods on the sign-in screen.'),
      const SizedBox(height: 32),
      _modeOption(
          DeviceMode.station,
          'Staff PIN',
          'Attendants, cashiers and managers · Assigned station',
          Icons.pin_outlined),
      const SizedBox(height: AppSpacing.sm),
      _modeOption(
          DeviceMode.personal,
          'Management',
          'Directors and managers · Work email & password',
          Icons.business_center_outlined),
      if (_selection == DeviceMode.station && stations.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.xl),
        DropdownButtonFormField<String>(
          key: ValueKey(_selectedStationId),
          initialValue: stations.any((s) => s.id == _selectedStationId)
              ? _selectedStationId
              : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Assigned station'),
          items: stations
              .map((s) => DropdownMenuItem(value: s.id, child: Text(s.name)))
              .toList(),
          onChanged: _busy
              ? null
              : (value) => setState(() => _selectedStationId = value),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text('Select the station assigned to your staff account.',
            style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
      if (_error != null) ...[
        const SizedBox(height: AppSpacing.lg),
        _message(_error!, error: true)
      ],
      const SizedBox(height: 40),
      _primaryButton('Continue', _selection == null ? null : _saveMode),
      const SizedBox(height: AppSpacing.md),
      Text('Your account determines what you can access.',
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant)),
    ]);
  }

  Widget _modeOption(
      DeviceMode mode, String title, String subtitle, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    final selected = _selection == mode;
    return Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected
              ? colors.primary.withValues(alpha: 0.05)
              : colors.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                  color: selected ? colors.primary : colors.outlineVariant,
                  width: selected ? 1.5 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy
                ? null
                : () => setState(() {
                      _selection = mode;
                      _error = null;
                    }),
            child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(children: [
                  Icon(icon,
                      size: 24,
                      color: selected ? colors.primary : colors.onSurface),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2)),
                        const SizedBox(height: 4),
                        Text(subtitle,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: colors.onSurfaceVariant)),
                      ])),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.chevron_right,
                      size: 20,
                      color:
                          selected ? colors.primary : colors.onSurfaceVariant),
                ])),
          ),
        ));
  }

  Widget _loginForm({bool twoColumn = false}) {
    final colors = Theme.of(context).colorScheme;
    final enabled = !_busy && (!_stationMode || !_security.isLockedOut);
    final boundStation = _boundStation;

    final fieldWidgets = <Widget>[
      if (_stationMode && _state.stations.isNotEmpty) ...[
        DropdownButtonFormField<String>(
          key: ValueKey('login-station-$_selectedStationId'),
          initialValue:
              _state.stations.any((s) => s.id == _selectedStationId)
                  ? _selectedStationId
                  : null,
          decoration:
              const InputDecoration(labelText: 'Your assigned station'),
          isExpanded: true,
          menuMaxHeight: 280,
          selectedItemBuilder: (context) => _state.stations
              .map(
                (s) => Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          items: _state.stations
              .map(
                (s) => DropdownMenuItem(
                  value: s.id,
                  child: Text(
                    s.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _busy ? null : _selectStation,
          validator: (value) =>
              value == null ? 'Select your assigned station.' : null,
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      _fieldLabel(_stationMode
          ? 'Registered name, staff ID or phone'
          : 'Work email'),
      const SizedBox(height: AppSpacing.xs),
      TextFormField(
        key: const ValueKey('login-identity'),
        controller: _identity,
        focusNode: _identityFocus,
        enabled: enabled && (_stationMode || _codeEmail == null),
        style: const TextStyle(fontSize: 16),
        autocorrect: false,
        textCapitalization: TextCapitalization.none,
        textInputAction: !_stationMode && _usePassword
            ? TextInputAction.next
            : (!_stationMode && _codeEmail == null
                ? TextInputAction.done
                : TextInputAction.next),
        autofillHints: _stationMode
            ? null
            : const [AutofillHints.username, AutofillHints.email],
        keyboardType:
            _stationMode ? TextInputType.text : TextInputType.emailAddress,
        decoration: InputDecoration(
            hintText: _stationMode
                ? 'Your registered name, staff ID or phone'
                : 'Enter your work email'),
        onFieldSubmitted: (_) {
          if (!_stationMode && _usePassword) {
            _passwordFocus.requestFocus();
          } else if (!_stationMode && _codeEmail == null) {
            _signIn();
          } else {
            _pinFocus.requestFocus();
          }
        },
        validator: (value) => value == null || value.trim().isEmpty
            ? (_stationMode
                ? 'Enter your registered identity.'
                : 'Enter your work email.')
            : !_stationMode && !ManagementCredentials.validEmail(value)
                ? 'Enter a valid email address.'
                : null,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
      if (!_stationMode && _usePassword) ...[
        const SizedBox(height: AppSpacing.md),
        _fieldLabel('Password'),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          key: const ValueKey('login-password'),
          controller: _password,
          focusNode: _passwordFocus,
          enabled: enabled,
          style: const TextStyle(fontSize: 16),
          obscureText: _obscurePassword,
          enableSuggestions: false,
          autocorrect: false,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: 'Enter your password',
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? 'Show password' : 'Hide password',
              onPressed: enabled
                  ? () => setState(() => _obscurePassword = !_obscurePassword)
                  : null,
              icon: Icon(_obscurePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined),
            ),
          ),
          validator: (value) => value == null || value.isEmpty
              ? 'Enter your password.'
              : null,
          onFieldSubmitted: (_) => _signIn(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
      ],
      if (_stationMode || (!_usePassword && _codeEmail != null)) ...[
        SizedBox(height: _stationMode ? 16 : 20),
        _fieldLabel(_stationMode ? 'Personal PIN' : 'Email verification code'),
        const SizedBox(height: AppSpacing.xs),
        TextFormField(
          key: const ValueKey('login-pin'),
          controller: _pin,
          focusNode: _pinFocus,
          enabled: enabled,
          style: const TextStyle(fontSize: 16),
          obscureText: _stationMode || _obscure,
          enableSuggestions: false,
          autofillHints:
              _stationMode ? null : const [AutofillHints.oneTimeCode],
          autocorrect: false,
          enableInteractiveSelection: !_stationMode,
          keyboardType:
              _stationMode ? TextInputType.none : TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(8)
          ],
          decoration: InputDecoration(
              hintText: _stationMode
                  ? 'Enter PIN using the keypad'
                  : 'Code from your email',
              suffixIcon: _stationMode
                  ? null
                  : IconButton(
                      tooltip: _obscure ? 'Show code' : 'Hide code',
                      onPressed: enabled
                          ? () => setState(() => _obscure = !_obscure)
                          : null,
                      icon: Icon(_obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined))),
          validator: (value) => value == null ||
                  (_stationMode
                      ? !RegExp(r'^\d{4,8}$').hasMatch(value)
                      : !ManagementCredentials.validCode(value))
              ? (_stationMode
                  ? 'Enter your 4–8 digit PIN.'
                  : 'Enter the 6–8 digit email code.')
              : null,
          onFieldSubmitted: (_) => _signIn(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
      ],
      if (!_stationMode && !_usePassword && _codeEmail != null) ...[
        const SizedBox(height: AppSpacing.sm),
        _message(
            'If this email has an invited account, a code has been sent. Check your inbox and spam folder.'),
        TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _codeEmail = null;
                      _pin.clear();
                      _submitted = false;
                      _error = null;
                    }),
            child: const Text('Change email or request another code')),
      ],
      if (!_stationMode) ...[
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _usePassword = !_usePassword;
                      _codeEmail = null;
                      _pin.clear();
                      _password.clear();
                      _error = null;
                      _submitted = false;
                    }),
            child: Text(_usePassword
                ? 'Sign in with email code instead'
                : 'Sign in with password instead'),
          ),
        ),
      ],
    ];

    final actionWidgets = <Widget>[
      if (_stationMode) ...[
        if (!twoColumn) const SizedBox(height: AppSpacing.sm),
        _keypad(enabled),
      ],
      if (_stationMode && _security.isLockedOut) ...[
        const SizedBox(height: AppSpacing.md),
        _message(() {
          final seconds = _security.lockoutSecondsRemaining;
          if (seconds < 60)
            return 'Sign-in locked. Try again in less than a minute.';
          final minutes = (seconds / 60).ceil();
          return 'Sign-in locked. Try again in ' +
              minutes.toString() +
              ' minute' +
              (minutes == 1 ? '' : 's') +
              '.';
        }(), error: true),
        TextButton(
            onPressed: () => showManagementUnlockDialog(context),
            child: const Text('Authorized management unlock')),
      ],
      if (_error != null) ...[
        const SizedBox(height: AppSpacing.md),
        _message(_error!, error: true)
      ],
      SizedBox(height: _stationMode ? (twoColumn ? 12 : 16) : 24),
      _primaryButton(
          !_stationMode && !_usePassword && _codeEmail == null
              ? 'Send sign-in code'
              : 'Sign in',
          enabled ? _signIn : null),
      TextButton(
          onPressed: _busy ? null : _accessHelp,
          child: const Text('Need access help?')),
      if (_stationMode)
        Padding(
            padding: EdgeInsets.only(top: twoColumn ? 6 : 12),
            child: Text('Shared device · Sign out after your shift.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant))),
    ];

    return Form(
        key: _form,
        autovalidateMode: _submitted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (SupabaseRepository.instance.configurationError != null) ...[
            _message(
                'This build is missing valid backend configuration. Contact your administrator.',
                error: true),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_stationMode) ...[
            _message(boundStation?.name ?? 'No station configured'),
            SizedBox(height: twoColumn ? AppSpacing.sm : AppSpacing.md),
          ],
          SegmentedButton<DeviceMode>(
            key: const ValueKey('login-method'),
            showSelectedIcon: MediaQuery.sizeOf(context).width >= 360,
            segments: [
              ButtonSegment(
                  value: DeviceMode.station,
                  label: const Text('Staff PIN',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  icon: MediaQuery.sizeOf(context).width < 360
                      ? null
                      : const Icon(Icons.pin_outlined)),
              ButtonSegment(
                  value: DeviceMode.personal,
                  label: const Text('Management',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  icon: MediaQuery.sizeOf(context).width < 360
                      ? null
                      : const Icon(Icons.business_center_outlined)),
            ],
            selected: {_preferences.mode!},
            onSelectionChanged:
                _busy ? null : (selection) => _switchMethod(selection.single),
          ),
          SizedBox(height: twoColumn ? AppSpacing.md : AppSpacing.xl),
          _heading(
              _stationMode
                  ? 'Sign in with your PIN'
                  : (_usePassword
                      ? 'Management sign-in'
                      : 'Sign in with email code'),
              _stationMode
                  ? 'For attendants, cashiers and branch managers. Select your station, then enter your staff identity and PIN.'
                  : (_usePassword
                      ? 'For directors and branch managers. Enter your registered work email and password.'
                      : 'For directors and managers with an invited work email. Enter your email to receive a sign-in code.')),
          SizedBox(height: _stationMode ? (twoColumn ? 16 : 20) : 28),
          if (twoColumn)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: fieldWidgets,
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: actionWidgets,
                  ),
                ),
              ],
            )
          else ...[
            ...fieldWidgets,
            ...actionWidgets,
          ],
          SizedBox(height: _stationMode ? 12 : 24),
          Divider(color: colors.outlineVariant),
          const SizedBox(height: AppSpacing.xs),
          Text('Your account role determines your workspace.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
        ]));
  }

  Widget _fieldLabel(String text) => Text(text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600));

  Widget _primaryButton(String label, VoidCallback? onPressed) => SizedBox(
      height: 48,
      child: FilledButton(
          onPressed: _busy ? null : onPressed,
          style: FilledButton.styleFrom(
              elevation: 0,
              backgroundColor: Theme.of(context).colorScheme.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          child: _busy
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary))
              : Text(label,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: -0.1))));

  Widget _message(String text, {bool error = false}) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
        liveRegion: error,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
              color: error ? AppColors.badSurface : const Color(0xFFF1F5F9),
              border: Border.all(
                  color: error
                      ? AppColors.bad.withValues(alpha: 0.25)
                      : colors.outlineVariant,
                  width: 1),
              borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(error ? Icons.info_outline : Icons.location_on_outlined,
                size: 18,
                color:
                    error ? AppColors.bad : colors.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
                child: Text(text,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: error
                            ? AppColors.badInk
                            : colors.onSurfaceVariant))),
          ]),
        ));
  }

  Widget _keypad(bool enabled) => Column(children: [
        for (final keys in [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
          ['Clear', '0', 'Backspace']
        ])
          Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                for (var i = 0; i < keys.length; i++) ...[
                  if (i != 0) const SizedBox(width: AppSpacing.xs),
                  Expanded(
                      child: SizedBox(
                          height: 48,
                          child: TactileBounce(
                              scaleDown: 0.93,
                              duration: const Duration(milliseconds: 100),
                              child: OutlinedButton(
                                  key: ValueKey('pin-key-${keys[i]}'),
                                  onPressed:
                                      enabled ? () => _editPin(keys[i]) : null,
                                  child: keys[i] == 'Backspace'
                                      ? const Icon(Icons.backspace_outlined,
                                          semanticLabel: 'Delete last PIN digit',
                                          size: 20)
                                      : Text(keys[i],
                                          style: TextStyle(
                                              fontSize:
                                                  keys[i] == 'Clear' ? 14 : 20,
                                              fontWeight: FontWeight.w500)))))),
                ],
              ])),
      ]);
}
