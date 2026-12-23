import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../main.dart';
import '../../models/reservation.dart';
import '../../providers/reservation_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import 'ai_suggestions_sheet.dart';
import 'upload_summary_screen.dart';

/// UI-03 Booking form: rental mode (FR-02), destination and pickup point (FR-01 step 4).
class BookingFormScreen extends StatelessWidget {
  const BookingFormScreen({super.key});

  Future<void> _openAiIdeas(BuildContext context, ReservationProvider p) async {
    final period = p.searchedPeriod!;
    final picked = await showAiSuggestionsSheet(context, days: period.days, groupSize: p.searchedGroup);
    if (picked != null) p.selectDestinationByName(picked);
  }

  Future<void> _changePickup(BuildContext context, ReservationProvider p) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.bgScreen,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pickup point', style: AppText.title()),
              const SizedBox(height: 12),
              for (final o in ReservationProvider.pickupOptions)
                MenuRow(
                  title: o,
                  showDivider: o != ReservationProvider.pickupOptions.last,
                  onTap: () => Navigator.pop(context, o),
                ),
            ],
          ),
        ),
      ),
    );
    if (result != null) p.setPickup(result);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ReservationProvider>();
    final van = p.van!;
    final period = p.searchedPeriod!;
    final withDriver = p.mode == RentalMode.withDriver;
    return Scaffold(
      body: Stack(
        children: [
          ScreenScroll(
            bottomSpace: 250,
            children: [
              const TopBar(title: 'Book your van'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(van.model, style: AppText.title(color: Colors.black)),
                    const SizedBox(height: 4),
                    Text('${fmtPeriod(period.start, period.end)} · ${p.searchedGroup} people',
                        style: AppText.caption()),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rental mode', style: AppText.headline()),
                  const SizedBox(height: 12),
                  SegmentedControl(
                    options: const ['Self-drive', 'With driver'],
                    selectedIndex: withDriver ? 1 : 0,
                    onChanged: (i) => p.setMode(i == 1 ? RentalMode.withDriver : RentalMode.selfDrive),
                  ),
                  if (!p.withDriverAvailable && !p.isLoadingForm) ...[
                    const SizedBox(height: 8),
                    Text(ReservationProvider.noDriverMessage,
                        key: const Key('noDriverNote'), style: AppText.caption(color: AppColors.cancelledText)),
                  ],
                  if (!withDriver) ...[
                    const SizedBox(height: 12),
                    VanqCheckbox(
                      label: 'I hold a valid driving licence',
                      value: p.hasLicence,
                      onChanged: p.setLicence,
                    ),
                  ],
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Destination', style: AppText.headline()),
                  const SizedBox(height: 12),
                  if (p.isLoadingForm)
                    const LinearProgressIndicator(key: Key('formLoading'))
                  else
                    ChipGroup(
                      options: [for (final d in p.destinations) d.name],
                      selected: p.destination?.name ?? '',
                      onSelected: p.selectDestinationByName,
                    ),
                  const SizedBox(height: 12),
                  VanqButton(
                    label: 'Get AI place ideas',
                    style: VanqButtonStyle.secondary,
                    onPressed: () => _openAiIdeas(context, p),
                  ),
                ],
              ),
              VanqTextField(
                key: ValueKey(p.pickup),
                label: 'Pickup point',
                hint: p.pickup,
                helper: 'Tap to change',
                readOnly: true,
                onTap: () => _changePickup(context, p),
              ),
              if (p.formError != null && p.formError != ReservationProvider.noDriverMessage)
                Text(p.formError!, style: AppText.caption(color: AppColors.cancelledText)),
            ],
          ),
          FloatingActionBar(
            children: [
              _PriceLine('Van rental · ${period.days} ${period.days == 1 ? 'day' : 'days'}', p.vanCharge.format()),
              _PriceLine('Driver fee', p.driverFee.format()),
              _PriceLine('Estimated total', p.estimate.format(), total: true),
              VanqButton(
                label: 'Continue',
                onPressed: p.canContinue
                    ? () => push(context, ChangeNotifierProvider.value(value: p, child: const UploadSummaryScreen()))
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriceLine extends StatelessWidget {
  const _PriceLine(this.label, this.value, {this.total = false});
  final String label;
  final String value;
  final bool total;

  @override
  Widget build(BuildContext context) {
    // The label wraps and the amount keeps its width, so large text never pushes the price off screen.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: total ? AppText.headline() : AppText.body(color: AppColors.textSecondary)),
        ),
        const SizedBox(width: 12),
        Text(value, style: total ? AppText.headline(color: AppColors.brandPrimary) : AppText.body()),
      ],
    );
  }
}
