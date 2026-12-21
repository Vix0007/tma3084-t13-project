import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/money.dart';
import '../../data/sample_data.dart' show SelectOption;
import '../../models/assignment_option.dart';
import '../../providers/assignment_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';

/// UI-09 Assign van & driver (FR-20). Pops with a short summary string.
///
/// [bookingId] comes from the booking review screen. Without it, demo mode shows the sample booking and
/// real mode shows an error (never a fake assignment).
class AssignVanDriverScreen extends StatelessWidget {
  const AssignVanDriverScreen({super.key, this.withDriver = true, this.bookingId});
  final bool withDriver;
  final String? bookingId;

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final id = bookingId ?? (withDriver ? 'demo-with-driver' : 'demo-self-drive');
    if (bookingId == null && !services.isDemo) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TopBar(title: 'Assign van & driver'),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Booking not found. Go back and open the booking again.', style: AppText.body()),
              ),
            ],
          ),
        ),
      );
    }
    return ChangeNotifierProvider(
      create: (_) => AssignmentProvider(services.assignment)..load(id),
      child: const _AssignView(),
    );
  }
}

class _AssignView extends StatelessWidget {
  const _AssignView();

  String _period(DateTime? a, DateTime? b) =>
      a == null || b == null ? '' : '${shortMytDate(a)} – ${shortMytDate(b)}';

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AssignmentProvider>();
    final o = p.options;
    return Scaffold(
      body: Stack(
        children: [
          ScreenScroll(
            bottomSpace: 190,
            children: [
              const TopBar(title: 'Assign van & driver'),
              if (p.isLoading && o == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandPrimary)),
                ),
              if (o != null) ...[
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${o.bookingRef}${o.customerName == null ? '' : ' · ${o.customerName}'}',
                          style: AppText.headline()),
                      const SizedBox(height: 4),
                      Text(
                          [
                            if (o.startAt != null) _period(o.startAt, o.endAt),
                            if (o.groupSize != null) '${o.groupSize} people',
                            o.withDriver ? 'With driver' : 'Self-drive',
                          ].join(' · '),
                          style: AppText.caption()),
                    ],
                  ),
                ),
                _Section(
                  title: 'Van',
                  hint: 'Vans with an overlapping booking can’t be selected.',
                  options: [
                    for (final v in o.vans)
                      SelectOption(
                        '${v.model} · ${v.plateNo}',
                        v.isFree
                            ? '${v.seats} seats · Free for this trip'
                            : v.tooSmall
                                ? '${v.seats} seats · too small for this group'
                                : 'Booked for ${v.clashRef} (${_period(v.clashStart, v.clashEnd)}) · clash',
                        enabled: v.isFree,
                      ),
                  ],
                  selected: o.vans.indexWhere((v) => v.vanId == p.selectedVanId),
                  onSelect: (i) => p.selectVan(o.vans[i].vanId),
                ),
                if (o.withDriver)
                  _Section(
                    title: 'Driver',
                    hint: 'Only drivers who are free for the whole trip can be picked.',
                    options: [
                      for (final DriverOption d in o.drivers)
                        SelectOption(
                          d.fullName,
                          d.isFree ? 'Free for this trip' : 'Assigned to ${d.clashRef} · clash',
                          enabled: d.isFree,
                        ),
                    ],
                    selected: o.drivers.indexWhere((d) => d.driverId == p.selectedDriverId),
                    onSelect: (i) => p.selectDriver(o.drivers[i].driverId),
                  ),
              ],
              if (p.errorMessage != null)
                Text(p.errorMessage!, style: AppText.body(color: AppColors.pendingText)),
            ],
          ),
          FloatingActionBar(
            children: [
              Text('The customer and driver are notified when you confirm.', style: AppText.caption()),
              VanqButton(
                label: p.isSaving ? 'Saving…' : 'Confirm assignment',
                onPressed: p.canConfirm
                    ? () async {
                        final summary = await p.confirm();
                        if (summary != null && context.mounted) {
                          showToast(context, summary.message);
                          Navigator.pop(context,
                              summary.driverName == null ? summary.vanPlate : '${summary.vanPlate} · Driver ${summary.driverName}');
                        }
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.hint,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final String hint;
  final List<SelectOption> options;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title, hint: hint),
        const SizedBox(height: 12),
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          SelectRow(option: options[i], selected: i == selected, onTap: () => onSelect(i)),
        ],
      ],
    );
  }
}
