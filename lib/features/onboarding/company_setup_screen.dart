import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../../core/constants/app_colors.dart';
import '../../core/navigation/shell_back_guard.dart';
import '../../core/network/supabase_repository.dart';
import '../../core/widgets/company_onboarding_card.dart';
import '../../core/widgets/operations_policy_setup_card.dart';
import '../../models/company_onboarding.dart';
import '../../models/station.dart';
import '../../models/user_profile.dart';
import '../../state/station_app_state.dart';
import '../admin/price_change_screen.dart';
import '../admin/staff_management_screen.dart';
import '../admin/station_setup_screen.dart';
import '../../core/widgets/discard_changes_dialog.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/operational_layout.dart';
import 'guided_setup_layout.dart';

/// Director-only, resumable setup. No local flag can declare live readiness.
class CompanySetupScreen extends StatefulWidget {
  const CompanySetupScreen(
      {super.key, required this.onContinue, required this.onSignOut})
      : _statusLoader = null;
  CompanySetupScreen._test(
      {required this.onContinue,
      required this.onSignOut,
      required Future<CompanyOnboarding> Function() statusLoader})
      : _statusLoader = statusLoader;
  @visibleForTesting
  factory CompanySetupScreen.forTesting(
      {required VoidCallback onContinue,
      required VoidCallback onSignOut,
      required Future<CompanyOnboarding> Function() statusLoader}) {
    if (kReleaseMode)
      throw StateError('Test setup loaders are disabled in release builds');
    return CompanySetupScreen._test(
        onContinue: onContinue,
        onSignOut: onSignOut,
        statusLoader: statusLoader);
  }
  final Future<CompanyOnboarding> Function()? _statusLoader;
  final VoidCallback onContinue, onSignOut;
  @override
  State<CompanySetupScreen> createState() => _CompanySetupScreenState();
}

class _CompanySetupScreenState extends State<CompanySetupScreen> {
  static const titles = [
    'Company details',
    'Approval rules',
    'Stations',
    'Tanks, nozzles & opening values',
    'Staff & sign-in',
    'Station sign-in',
    'Review setup'
  ];
  final repo = SupabaseRepository.instance;
  final state = StationAppState.instance;
  CompanyOnboarding? status;
  List<Station> stations = [];
  String? selectedStation, error;
  int? selectedStep;
  int requestGeneration = 0;
  bool loading = true, openingPage = false;

  bool get authorized =>
      state.currentUser.isActive && state.currentUser.role == UserRole.director;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final generation = ++requestGeneration;
    final actor = repo.authUserId;
    final profile = state.currentUser.id;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (!authorized || (actor == null && widget._statusLoader == null))
        throw StateError('Verified director required');
      final data = widget._statusLoader == null
          ? CompanyOnboarding.fromJson(await repo.companyOnboardingStatus())
          : await widget._statusLoader!();
      final branches = await repo.fetchAllStations();
      await state.refreshAuthenticatedPolicy();
      if (!mounted ||
          generation != requestGeneration ||
          repo.authUserId != actor ||
          state.currentUser.id != profile ||
          !authorized) return;
      if (branches.length != data.stationCount)
        throw StateError(
            'The station list changed while setup was loading. Tap retry to reload the latest configuration.');
      setState(() {
        status = data;
        stations = branches;
        selectedStep ??= data.resumeStep;
        if (!branches.any((s) => s.id == selectedStation))
          selectedStation = branches.firstOrNull?.id;
      });
    } catch (e) {
      if (mounted && generation == requestGeneration) {
        setState(() {
          if (e is StateError && e.message.length > 30) {
            error = e.message;
          } else {
            error =
                'Setup could not be loaded. Your administrator must activate the verified director account and onboarding backend. Connect and retry; a website is not required.';
          }
        });
      }
    } finally {
      if (mounted && generation == requestGeneration)
        setState(() => loading = false);
    }
  }

  Future<void> closeEntry(BuildContext pageContext) async {
    if (ShellBackGuard.hasUnsavedWork) {
      final discard = await confirmDiscardChanges(
        pageContext,
        title: 'Discard unsaved entries?',
        message:
            'Saved configuration will remain. Unsubmitted entries will be discarded.',
      );
      if (discard != true || !pageContext.mounted) return;
    }
    if (pageContext.mounted) Navigator.pop(pageContext);
  }

  Future<void> openPage(Widget Function(VoidCallback close) builder,
      {bool stationRequired = false}) async {
    if (openingPage || loading || !authorized) return;
    setState(() {
      openingPage = true;
      error = null;
    });
    final actor = repo.authUserId;
    try {
      if (stationRequired) {
        final station =
            stations.where((s) => s.id == selectedStation).firstOrNull;
        if (station == null || state.isSyncingWithRemote)
          throw StateError('Station unavailable');
        state.switchStation(station, refresh: false);
        await state.syncWithSupabase();
        if (state.currentStationId != station.id)
          throw StateError('Station changed');
      }
      if (!mounted || repo.authUserId != actor || !authorized) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (pageContext) => PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) closeEntry(pageContext);
              },
              child: builder(() => closeEntry(pageContext)))));
      if (mounted && authorized && repo.authUserId == actor) await load();
    } catch (_) {
      if (mounted)
        setState(() => error =
            'Could not open station setup. Wait for station loading, check your connection and retry.');
    } finally {
      if (mounted) setState(() => openingPage = false);
    }
  }

  Future<void> addStation() async {
    final result = await Navigator.of(context).push<_StationEntryResult>(
      MaterialPageRoute(
          builder: (_) => _NewStationPage(
                completed: status?.configuredSteps ?? [],
                onChooseStep: (step) {
                  if (mounted) setState(() => selectedStep = step);
                },
              )),
    );
    if (mounted && authorized) {
      await load();
      if (mounted && result != null)
        setState(() {
          selectedStation = result.station.id;
          selectedStep = result.continueSetup ? 3 : 2;
        });
    }
  }

  Widget stationSelector() => DropdownButtonFormField<String>(
        key: ValueKey(selectedStation),
        initialValue: selectedStation,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Station to configure'),
        items: stations
            .map((s) => DropdownMenuItem(
                value: s.id, child: Text('${s.name} · ${s.code}')))
            .toList(),
        onChanged: openingPage || loading
            ? null
            : (value) => setState(() => selectedStation = value),
      );

  Widget stepContent(int step) {
    switch (step) {
      case 0:
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                  'Use the company name your team will see on reports and station accounts.'),
              const SizedBox(height: AppSpacing.md),
              if (status!.workspace != null)
                Text((status!.workspace!['company_name'] as String?) ??
                    'Company name not recorded'),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                  onPressed: () async {
                    await showCompanyDetailsEditor(context,
                        workspace: status!.workspace);
                    if (mounted && authorized) await load();
                  },
                  child: Text(status!.workspace == null
                      ? 'Enter company details'
                      : 'Edit company details')),
            ]);
      case 1:
        return OperationsPolicySetupCard(onChanged: load);
      case 2:
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                  'Add your branches here. Select an existing branch to continue its setup.'),
              const SizedBox(height: AppSpacing.md),
              for (final station in stations)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.local_gas_station_outlined),
                    title: Text(station.name),
                    subtitle: Text(station.code)),
              OutlinedButton.icon(
                  onPressed: addStation,
                  icon: const Icon(Icons.add),
                  label: const Text('Add station')),
            ]);
      case 3:
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                  'Choose a station. Connect its tanks and nozzles, then enter its starting stock, meter readings and fuel prices. Use the actual readings taken at the station.'),
              const SizedBox(height: AppSpacing.md),
              stationSelector(),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                  onPressed: stations.isEmpty
                      ? null
                      : () => openPage(
                          (close) => StationSetupScreen(onBack: close),
                          stationRequired: true),
                  child:
                      const Text('Set up tanks, nozzles & starting readings')),
              OutlinedButton(
                  onPressed: stations.isEmpty
                      ? null
                      : () => openPage(
                          (close) => PriceChangeScreen(
                              onBack: close, onSuccess: close),
                          stationRequired: true),
                  child: const Text('Set fuel prices')),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                  'Before the first shift, check starting cash, customer balances and physical stock against your records.'),
            ]);
      case 4:
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  '${status!.staffCount} active staff records. ${status!.unlinkedStaff < 0 ? 'Sign-in setup could not be checked' : '${status!.unlinkedStaff} staff accounts still need sign-in setup'}.'),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                  'Add each person and their station and responsibilities. Attendants, cashiers and managers can use a station PIN. Directors use their work email.'),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                  onPressed: () =>
                      openPage((close) => StaffManagementScreen(onBack: close)),
                  child: const Text('Manage staff records')),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                  'Ask each person to test their sign-in. Work-email access must be set up by your administrator. Creating a staff record does not grant director access.'),
            ]);
      case 5:
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.tablet_android_outlined, size: 44),
              const SizedBox(height: AppSpacing.md),
              const Text(
                  'At each station, choose Staff PIN on the sign-in screen. Select the correct station and let each person test their own account.'),
              const SizedBox(height: AppSpacing.md),
              Text(status!.tabletAuthenticationAvailable
                  ? 'Staff sign-in is available. Test a staff PIN on the station device before the first shift.'
                  : 'Staff sign-in could not be checked. Check the internet connection and ask your administrator for help, then refresh.'),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                  'Use separate staff accounts on shared devices and sign out when finished. This page checks sign-in availability; it does not register or approve devices.'),
            ]);
      default:
        return _buildReadinessChecklist();
    }
  }

  Widget _buildReadinessChecklist() {
    final colors = Theme.of(context).colorScheme;
    final items = <_ReadinessChecklistItem>[
      _ReadinessChecklistItem(
        stepIndex: 0,
        title: titles[0],
        state: status!.workspace != null
            ? SetupReadinessState.complete
            : SetupReadinessState.incomplete,
        detail: status!.workspace != null
            ? 'Company registered: ${status!.workspace!['company_name'] ?? 'name not recorded'}'
            : 'Add the company name',
      ),
      _ReadinessChecklistItem(
        stepIndex: 1,
        title: titles[1],
        state: status!.policyConfigured
            ? SetupReadinessState.complete
            : SetupReadinessState.incomplete,
        detail: status!.policyConfigured
            ? 'Your approval rules have been saved'
            : 'Add the approval rules agreed by your company',
      ),
      _ReadinessChecklistItem(
        stepIndex: 2,
        title: titles[2],
        state: status!.stationCount > 0
            ? SetupReadinessState.complete
            : SetupReadinessState.incomplete,
        detail: status!.stationCount > 0
            ? '${status!.stationCount} station branch(es) registered in database'
            : 'No operational station branches added yet',
      ),
      _ReadinessChecklistItem(
        stepIndex: 3,
        title: titles[3],
        state: status!.infrastructureConfigured
            ? SetupReadinessState.needsReview
            : SetupReadinessState.incomplete,
        detail: status!.infrastructureConfigured
            ? 'Tanks and nozzles are saved. Check their starting readings and stock.'
            : 'Add tanks, connect nozzles and record starting values',
      ),
      _ReadinessChecklistItem(
        stepIndex: 4,
        title: titles[4],
        state: status!.staffCount == 0
            ? SetupReadinessState.incomplete
            : (status!.unlinkedStaff > 0 || status!.unlinkedStaff < 0)
                ? SetupReadinessState.needsReview
                : SetupReadinessState.complete,
        detail: status!.staffCount == 0
            ? 'Add your staff'
            : status!.unlinkedStaff > 0
                ? '${status!.staffCount} staff profile(s); ${status!.unlinkedStaff} staff account(s) still need sign-in setup'
                : '${status!.staffCount} staff account(s) have sign-in access',
      ),
      _ReadinessChecklistItem(
        stepIndex: 5,
        title: titles[5],
        state: !status!.tabletAuthenticationAvailable
            ? SetupReadinessState.blocked
            : SetupReadinessState.needsReview,
        detail: !status!.tabletAuthenticationAvailable
            ? 'Staff sign-in could not be checked'
            : 'Staff sign-in is available. Test it on your station device.',
      ),
    ];

    final completeCount =
        items.where((i) => i.state == SetupReadinessState.complete).length;
    final incompleteCount =
        items.where((i) => i.state == SetupReadinessState.incomplete).length;
    final needsReviewCount =
        items.where((i) => i.state == SetupReadinessState.needsReview).length;
    final blockedCount =
        items.where((i) => i.state == SetupReadinessState.blocked).length;

    final dark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildCountBadge(
                '$completeCount Complete',
                dark ? AppColors.darkOkInk : Colors.green.shade800,
                dark ? AppColors.darkOkSurface : Colors.green.shade50),
            _buildCountBadge(
                '$incompleteCount Incomplete',
                dark ? AppColors.darkWarnInk : Colors.orange.shade800,
                dark ? AppColors.darkWarnSurface : Colors.orange.shade50),
            _buildCountBadge(
                '$needsReviewCount Needs Review',
                dark ? AppColors.darkBankInk : Colors.blue.shade800,
                dark ? AppColors.darkInput : Colors.blue.shade50),
            _buildCountBadge(
                '$blockedCount Blocked',
                dark ? AppColors.darkBadInk : colors.error,
                dark
                    ? AppColors.darkBadSurface
                    : colors.errorContainer.withValues(alpha: 0.3)),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        for (final item in items) ...[
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => selectedStep = item.stepIndex),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      item.state.icon,
                      color: item.state.color(colors, dark),
                      size: 22,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: item.state.surfaceColor(colors, dark),
                                  borderRadius: AppRadii.badgeRadius,
                                  border: Border.all(
                                    color: item.state
                                        .color(colors, dark)
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Text(
                                  item.state.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: item.state.color(colors, dark),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.detail,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _buildGoLiveSeparationBanner(colors),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton(
          onPressed: widget.onContinue,
          child: const Text('Open dashboard — finish setup later'),
        ),
      ],
    );
  }

  Widget _buildGoLiveSeparationBanner(ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: AppRadii.cardRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.checklist_outlined, color: colors.primary, size: 20),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Before your first shift',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Check actual tank stock, opening meter readings, starting cash and staff sign-in before recording your first shift.',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 10),
          Text(
            'Saved setup details are a starting point. Review them with the people who will run the station and keep your paper records during introduction.',
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildCountBadge(String label, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = selectedStep ?? 0;
    final colors = Theme.of(context).colorScheme;
    const descriptions = [
      'Start with the company details used on your station accounts and reports.',
      'Record the approval rules agreed by your company.',
      'Keep each branch’s sales, stock and cash accounts together.',
      'Connect the forecourt, then record the values you are starting with.',
      'Give each person a named account and the right station responsibilities.',
      'Help your team sign in on the devices they will use at the station.',
      'Check what has been saved and what still needs attention.',
    ];
    return GuidedSetupLayout(
      step: step,
      initials: state.currentUser.displayName.isEmpty
          ? 'A'
          : state.currentUser.displayName[0].toUpperCase(),
      completed: status?.configuredSteps ?? [],
      onSelectStep: openingPage || loading
          ? null
          : (value) => setState(() => selectedStep = value),
      actions: [
        PopupMenuButton<String>(
            tooltip: 'Setup actions',
            onSelected: (value) {
              if (value == 'dashboard') widget.onContinue();
              if (value == 'refresh' && !loading && !openingPage) load();
              if (value == 'logout') widget.onSignOut();
            },
            itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'dashboard', child: Text('Back to dashboard')),
                  PopupMenuItem(
                      value: 'refresh', child: Text('Refresh saved progress')),
                  PopupMenuItem(value: 'logout', child: Text('Sign out')),
                ])
      ],
      upNext: step == 2 ? const StationSetupNext() : null,
      content: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              OperationalPageHeader(
                  eyebrow: 'Step ${step + 1} of ${titles.length}',
                  title: titles[step],
                  description: descriptions[step]),
              if (error != null) ...[
                Text(error!, style: TextStyle(color: colors.error)),
                TextButton(onPressed: load, child: const Text('Retry setup')),
              ],
              if (status != null && authorized) ...[
                IgnorePointer(ignoring: openingPage, child: stepContent(step)),
                if (openingPage) const LinearProgressIndicator(),
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 24),
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      OutlinedButton(
                          onPressed: step == 0 || openingPage
                              ? null
                              : () => setState(() => selectedStep = step - 1),
                          child: const Text('Back')),
                      if (step < titles.length - 1)
                        FilledButton.icon(
                            key: const ValueKey('setup-next'),
                            onPressed: openingPage
                                ? null
                                : () => setState(() => selectedStep = step + 1),
                            label: const Text('Next step'),
                            icon: const Icon(Icons.arrow_forward, size: 18)),
                    ]),
                const SizedBox(height: 28),
                Text(
                    '${status!.configuredSteps.take(6).where((saved) => saved).length} of 6 setup items saved',
                    style: TextStyle(
                        fontSize: 12, color: colors.onSurfaceVariant)),
              ],
            ]),
    );
  }
}

class _StationEntryResult {
  const _StationEntryResult(this.station, this.continueSetup);
  final Station station;
  final bool continueSetup;
}

class _NewStationPage extends StatefulWidget {
  const _NewStationPage({required this.onChooseStep, required this.completed});
  final List<bool> completed;
  final ValueChanged<int> onChooseStep;
  @override
  State<_NewStationPage> createState() => _NewStationPageState();
}

class _NewStationPageState extends State<_NewStationPage> {
  final code = TextEditingController(),
      name = TextEditingController(),
      address = TextEditingController();
  final form = GlobalKey<FormState>();
  bool saving = false, dirty = false, interlocked = false;
  String? error;
  @override
  void dispose() {
    code.dispose();
    name.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> close({int? step}) async {
    if (saving) return;
    if (dirty) {
      final discard = await confirmDiscardChanges(
        context,
        title: 'Discard station details?',
        message: 'These station details have not been saved yet.',
      );
      if (discard != true || !mounted) return;
    }
    if (mounted) {
      Navigator.pop(context);
      if (step != null) widget.onChooseStep(step);
    }
  }

  Future<void> save({bool continueSetup = true}) async {
    if (saving || !(form.currentState?.validate() ?? false)) return;
    final state = StationAppState.instance;
    final actor = SupabaseRepository.instance.authUserId;
    if (!state.currentUser.isActive ||
        state.currentUser.role != UserRole.director ||
        actor == null) {
      setState(() => error = 'A verified director session is required.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final station = await state.registerNewStation(
        code: code.text,
        name: name.text,
        address: address.text,
        hasInterlockedTanks: interlocked);
    if (!mounted) return;
    if (station == null || actor != SupabaseRepository.instance.authUserId) {
      setState(() {
        saving = false;
        error =
            'Not saved. Check your connection, station-code uniqueness and backend activation.';
      });
      return;
    }
    dirty = false;
    Navigator.pop(context, _StationEntryResult(station, continueSetup));
  }

  void changed(String _) => setState(() {
        dirty = true;
        error = null;
      });
  Widget field(String label, Widget input, {String? helper}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Semantics(label: label, child: input),
        if (helper != null) ...[
          const SizedBox(height: 8),
          Text(helper,
              style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant))
        ],
      ]);

  Widget arrangement(bool value, String title, String detail, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    final selected = interlocked == value;
    return Semantics(
        button: true,
        selected: selected,
        child: Material(
            color: selected
                ? colors.primary.withValues(alpha: .04)
                : colors.surface,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
                side: BorderSide(
                    color: selected ? colors.primary : colors.outlineVariant,
                    width: selected ? 2 : 1)),
            child: InkWell(
              key: ValueKey(value ? 'interlocked-tanks' : 'fixed-tanks'),
              borderRadius: BorderRadius.circular(6),
              onTap: saving
                  ? null
                  : () => setState(() {
                        interlocked = value;
                        dirty = true;
                      }),
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                            selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            size: 23,
                            color: selected
                                ? colors.primary
                                : colors.onSurfaceVariant),
                        const SizedBox(width: 16),
                        Icon(icon, size: 38, color: colors.onSurface),
                        const SizedBox(width: 18),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(title,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              Text(detail,
                                  style: TextStyle(
                                      fontSize: 15,
                                      height: 1.4,
                                      color: selected
                                          ? colors.primary
                                          : colors.onSurfaceVariant)),
                            ])),
                      ])),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
        canPop: !dirty && !saving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) close();
        },
        child: GuidedSetupLayout(
          step: 2,
          completed: widget.completed,
          onSelectStep: saving
              ? null
              : (step) {
                  if (step != 2) close(step: step);
                },
          actions: [
            IconButton(
                tooltip: 'Back to setup',
                onPressed: saving ? null : () => close(),
                icon: const Icon(Icons.arrow_back))
          ],
          initials: StationAppState.instance.currentUser.displayName.isEmpty
              ? 'A'
              : StationAppState.instance.currentUser.displayName[0]
                  .toUpperCase(),
          upNext: const StationSetupNext(),
          content: LayoutBuilder(
              builder: (context, bounds) => Form(
                  key: form,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('STATION SETUP',
                            style: TextStyle(
                                fontSize: 12,
                                letterSpacing: 2,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant)),
                        const SizedBox(height: 20),
                        Text('Add your station',
                            style: TextStyle(
                                fontSize: bounds.maxWidth < 500 ? 34 : 48,
                                height: 1.1,
                                letterSpacing: -1.2,
                                fontWeight: FontWeight.w800,
                                color: colors.onSurface)),
                        const SizedBox(height: 12),
                        Text(
                            'Keep this branch’s sales, stock and cash accounts together.',
                            style: TextStyle(
                                fontSize: bounds.maxWidth < 500 ? 17 : 20,
                                height: 1.4,
                                color: colors.onSurfaceVariant)),
                        const SizedBox(height: 40),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ActionChip(
                            avatar: const Icon(Icons.bolt, size: 16),
                            label: const Text('Quick-Fill Preset: Lekki Station'),
                            onPressed: saving
                                ? null
                                : () {
                                    setState(() {
                                      name.text = 'Lekki Expressway Station';
                                      code.text = 'LEKKI-01';
                                      address.text = 'Lekki-Epe Expressway, Lagos';
                                      interlocked = false;
                                      changed('');
                                    });
                                  },
                          ),
                        ),
                        const SizedBox(height: 24),
                        field(
                            'Station name',
                            TextFormField(
                                key: const ValueKey('station-name'),
                                controller: name,
                                style: const TextStyle(fontSize: 16),
                                enabled: !saving,
                                maxLength: 100,
                                onChanged: changed,
                                decoration: const InputDecoration(
                                    hintText: 'e.g. Main Station',
                                    hintStyle: TextStyle(fontSize: 16),
                                    counterText: ''),
                                validator: (value) =>
                                    CompanyOnboarding.validCompanyName(
                                            value ?? '')
                                        ? null
                                        : 'Enter a station name.')),
                        const SizedBox(height: 32),
                        field(
                            'Station code',
                            TextFormField(
                                key: const ValueKey('station-code'),
                                controller: code,
                                style: const TextStyle(fontSize: 16),
                                enabled: !saving,
                                maxLength: 20,
                                onChanged: changed,
                                textCapitalization:
                                    TextCapitalization.characters,
                                decoration: const InputDecoration(
                                    hintText: 'Enter station code',
                                    hintStyle: TextStyle(fontSize: 16),
                                    counterText: ''),
                                validator: (value) => RegExp(
                                            r'^[A-Z0-9][A-Z0-9-]{0,19}$')
                                        .hasMatch(
                                            (value ?? '').trim().toUpperCase())
                                    ? null
                                    : 'Use letters, numbers and hyphens.'),
                            helper:
                                'Use a short code to identify this station, e.g. MAIN, IKEJA, ABEOKUTA.'),
                        const SizedBox(height: 32),
                        field(
                            'Location (optional)',
                            TextFormField(
                                key: const ValueKey('station-location'),
                                controller: address,
                                style: const TextStyle(fontSize: 16),
                                enabled: !saving,
                                maxLength: 1000,
                                onChanged: changed,
                                decoration: const InputDecoration(
                                    hintText:
                                        'Enter address or description (optional)',
                                    hintStyle: TextStyle(fontSize: 16),
                                    counterText: ''))),
                        const SizedBox(height: 32),
                        const Divider(),
                        const SizedBox(height: 28),
                        const Text('Tank arrangement',
                            style: TextStyle(
                                fontSize: 23, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Text(
                            'Choose how fuel is supplied to your pumps at this station.',
                            style: TextStyle(
                                fontSize: 16,
                                height: 1.4,
                                color: colors.onSurfaceVariant)),
                        const SizedBox(height: 24),
                        if (bounds.maxWidth >= 620)
                          IntrinsicHeight(
                              child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                Expanded(
                                    child: arrangement(
                                        false,
                                        'Fixed tanks',
                                        'Each nozzle keeps its assigned tank.',
                                        Icons.propane_tank_outlined)),
                                const SizedBox(width: 22),
                                Expanded(
                                    child: arrangement(
                                        true,
                                        'Interlocked tanks',
                                        'Record the supplying tank and each switch.',
                                        Icons.account_tree_outlined)),
                              ]))
                        else ...[
                          arrangement(
                              false,
                              'Fixed tanks',
                              'Each nozzle keeps its assigned tank.',
                              Icons.propane_tank_outlined),
                          const SizedBox(height: 16),
                          arrangement(
                              true,
                              'Interlocked tanks',
                              'Record the supplying tank and each switch.',
                              Icons.account_tree_outlined),
                        ],
                        if (error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 20),
                              child: Text(error!,
                                  style: TextStyle(color: colors.error))),
                        const SizedBox(height: 40),
                        const Divider(),
                        const SizedBox(height: 26),
                        LayoutBuilder(builder: (context, footer) {
                          final back = OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                  textStyle: const TextStyle(fontSize: 16),
                                  minimumSize: const Size(96, 48)),
                              onPressed: saving ? null : () => close(),
                              child: const Text('Back'));
                          final next = FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  textStyle: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600),
                                  minimumSize: const Size(48, 48),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 14)),
                              onPressed: saving ? null : () => save(),
                              label: Text(saving
                                  ? 'Saving…'
                                  : 'Save station & continue'),
                              icon: const Icon(Icons.arrow_forward, size: 19),
                              iconAlignment: IconAlignment.end);
                          final later = TextButton(
                              style: TextButton.styleFrom(
                                  textStyle: const TextStyle(fontSize: 16)),
                              onPressed: saving
                                  ? null
                                  : () => save(continueSetup: false),
                              child: const Text('Save and finish later',
                                  style: TextStyle(
                                      decoration: TextDecoration.underline)));
                          if (footer.maxWidth >= 650)
                            return Row(children: [
                              back,
                              const SizedBox(width: 16),
                              Flexible(child: next),
                              Expanded(
                                  child: Align(
                                      alignment: Alignment.centerRight,
                                      child: later))
                            ]);
                          return Wrap(
                              spacing: 16,
                              runSpacing: 16,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [back, next, later]);
                        }),
                      ]))),
        ));
  }
}

enum SetupReadinessState {
  complete,
  incomplete,
  needsReview,
  blocked;

  String get label {
    switch (this) {
      case SetupReadinessState.complete:
        return 'Complete';
      case SetupReadinessState.incomplete:
        return 'Incomplete';
      case SetupReadinessState.needsReview:
        return 'Needs review';
      case SetupReadinessState.blocked:
        return 'Blocked';
    }
  }

  Color color(ColorScheme colors, bool dark) {
    switch (this) {
      case SetupReadinessState.complete:
        return dark ? AppColors.darkOkInk : AppColors.primary;
      case SetupReadinessState.incomplete:
        return dark ? AppColors.darkWarnInk : Colors.orange.shade800;
      case SetupReadinessState.needsReview:
        return dark ? AppColors.darkBankInk : Colors.blue.shade700;
      case SetupReadinessState.blocked:
        return dark ? AppColors.darkBadInk : colors.error;
    }
  }

  Color surfaceColor(ColorScheme colors, bool dark) {
    switch (this) {
      case SetupReadinessState.complete:
        return dark ? AppColors.darkOkSurface : AppColors.lightEmerald;
      case SetupReadinessState.incomplete:
        return dark ? AppColors.darkWarnSurface : Colors.orange.shade50;
      case SetupReadinessState.needsReview:
        return dark ? AppColors.darkInput : Colors.blue.shade50;
      case SetupReadinessState.blocked:
        return dark
            ? AppColors.darkBadSurface
            : colors.errorContainer.withValues(alpha: 0.3);
    }
  }

  IconData get icon {
    switch (this) {
      case SetupReadinessState.complete:
        return Icons.check_circle_outline;
      case SetupReadinessState.incomplete:
        return Icons.pending_outlined;
      case SetupReadinessState.needsReview:
        return Icons.rate_review_outlined;
      case SetupReadinessState.blocked:
        return Icons.block_outlined;
    }
  }
}

class _ReadinessChecklistItem {
  final int stepIndex;
  final String title;
  final SetupReadinessState state;
  final String detail;

  const _ReadinessChecklistItem({
    required this.stepIndex,
    required this.title,
    required this.state,
    required this.detail,
  });
}
