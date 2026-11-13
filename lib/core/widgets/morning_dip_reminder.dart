import 'dart:async';
import 'package:flutter/material.dart';
import '../../state/station_app_state.dart';
import '../offline/offline_sync_service.dart';

/// A daily reminder, never a gate on sales or shift opening.
class MorningDipReminder extends StatefulWidget {
  const MorningDipReminder(
      {super.key, required this.state, required this.onRecord});
  final StationAppState state;
  final VoidCallback onRecord;
  @override
  State<MorningDipReminder> createState() => _MorningDipReminderState();
}

class _MorningDipReminderState extends State<MorningDipReminder> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([widget.state, OfflineSyncService.instance]),
        builder: (context, _) {
          final state = widget.state;
          final now = DateTime.now();
          final tanks = state.tanks;
          if (tanks.isEmpty) return const SizedBox.shrink();
          final confirmed =
              tanks.where((tank) => state.dailyDipConfirmed(tank, now)).length;
          final pending = tanks
              .where((tank) =>
                  !state.dailyDipConfirmed(tank, now) &&
                  state.dailyDipQueued(tank, now))
              .length;
          final missing = tanks.length - confirmed - pending;
          if (confirmed == tanks.length) return const SizedBox.shrink();
          final scheme = Theme.of(context).colorScheme;
          return Material(
              color: scheme.secondaryContainer,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Icon(Icons.straighten, size: 20)),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(
                                'Morning tank dips: $confirmed of ${tanks.length} confirmed today',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            Text(
                                '${missing > 0 ? '$missing still to record. ' : ''}${pending > 0 ? '$pending saved on this device, waiting to sync. ' : ''}Sales can continue.'),
                            TextButton(
                                onPressed: widget.onRecord,
                                child: const Text('Record / view tank dips')),
                          ])),
                    ]),
              ));
        },
      );
}
