import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../data/sample_data.dart' show BookingStatus;
import '../../models/trip.dart';
import '../../providers/trip_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import '../shared/profile_screen.dart';

/// UI-07 Trip schedule (FR-21): the signed-in driver's own trips, Start / End trip.
class TripScheduleScreen extends StatelessWidget {
  const TripScheduleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    return ChangeNotifierProvider(
      create: (_) => TripProvider(services.trips)..load(),
      child: const _TripScheduleView(),
    );
  }
}

class _TripScheduleView extends StatelessWidget {
  const _TripScheduleView();

  Future<void> _onAction(BuildContext context, Trip trip) async {
    final p = context.read<TripProvider>();
    if (trip.status == BookingStatus.ongoing) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.bgSurface,
          title: Text('End this trip?', style: AppText.title()),
          content: Text(
            'The van is marked as returned and the trip counts toward your salary.',
            style: AppText.body(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel', style: AppText.label(color: AppColors.textSecondary)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('End trip', style: AppText.label(color: AppColors.brandPrimary)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    final result = await p.advance(trip);
    if (!context.mounted) return;
    if (result == BookingStatus.ongoing) {
      showToast(context, 'Trip started – drive safe!');
    } else if (result == BookingStatus.completed) {
      showToast(context, 'Trip ${trip.ref} completed');
    } else if (p.actionError != null) {
      showToast(context, p.actionError!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<TripProvider>();
    final upcoming = p.tab == TripTab.upcoming;
    final list = p.visible;

    return ScreenScroll(
      children: [
        PageHeader(overline: 'Hi, ${signedInName(context, sample: 'Ahmad')}', title: 'My trips'),
        ChipGroup(
          options: const ['Upcoming', 'Completed'],
          selected: upcoming ? 'Upcoming' : 'Completed',
          onSelected: (v) => p.selectTab(v == 'Upcoming' ? TripTab.upcoming : TripTab.completed),
        ),
        if (p.loadFailure != null)
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.loadFailure!.message, style: AppText.body(color: AppColors.pendingText)),
                const SizedBox(height: 12),
                VanqButton(label: 'Retry', onPressed: p.isLoading ? null : p.load),
              ],
            ),
          )
        else if (p.isLoading && !p.hasLoaded)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
              // SRS FR-21: no trips at all -> "No trips assigned yet".
              p.trips.isEmpty
                  ? 'No trips assigned yet'
                  : (upcoming ? 'No upcoming trips.' : 'No completed trips yet.'),
              style: AppText.body(color: AppColors.textSecondary),
            ),
          )
        else
          Column(
            children: [
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) const SizedBox(height: 16),
                TripCard(
                  trip: list[i],
                  now: p.now,
                  busy: p.isUpdating,
                  onAction: () => _onAction(context, list[i]),
                ),
              ],
            ],
          ),
      ],
    );
  }
}
