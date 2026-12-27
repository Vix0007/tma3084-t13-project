import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/sample_data.dart' show FleetVan;
import '../../main.dart';
import '../../models/admin_booking.dart';
import '../../providers/admin_bookings_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import '../shared/profile_screen.dart';
import 'admin_booking_view.dart';

/// UI-08 Admin dashboard: live bookings that need review, the fleet today and the current prices.
class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminBookingsProvider>();
    final pending = p.pending;
    final fleet = p.fleetToday(DateTime.now());
    return ScreenScroll(
      children: [
        PageHeader(
          overline: 'Van Sewa Samariang',
          title: 'Dashboard',
          trailing: InitialsAvatar(
            initialsOf(signedInName(context, sample: adminProfile.name)),
            size: 44,
            onTap: () => push(context, const ProfileScreen(data: adminProfile, showBack: true)),
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: StatCard(value: '${pending.length}', label: 'Pending bookings')),
              const SizedBox(width: 12),
              Expanded(child: StatCard(value: '${p.confirmedCount}', label: 'Confirmed trips')),
              const SizedBox(width: 12),
              Expanded(child: StatCard(value: '${p.ongoingCount}', label: 'On the road now')),
            ],
          ),
        ),
        if (p.loadError != null)
          _LoadError(message: p.loadError!, onRetry: () => context.read<AdminBookingsProvider>().load()),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(
              'Needs your review',
              hint: 'Confirm within 48 hours, or the booking is cancelled automatically.',
            ),
            const SizedBox(height: 12),
            if (p.isLoading && !p.hasLoaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator(color: AppColors.brandPrimary)),
              )
            else if (pending.isEmpty && p.loadError == null)
              Text('No bookings are waiting for review.', style: AppText.body()),
            for (var i = 0; i < pending.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              BookingCard(
                adminCardInfo(pending[i]),
                onTap: () => openBookingReview(context, pending[i].bookingId),
              ),
            ],
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fleet today', style: AppText.headline()),
            const SizedBox(height: 12),
            if (fleet.isEmpty)
              Text('No vans to show.', style: AppText.body())
            else
              ListCard(
                children: [
                  for (var i = 0; i < fleet.length; i++) _FleetRow(fleet[i], showDivider: i < fleet.length - 1),
                ],
              ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(
              'Pricing',
              hint: 'Only you can change rates. Existing bookings keep their quoted price.',
            ),
            const SizedBox(height: 12),
            RowsCard(
              children: [
                for (final r in p.priceRules) ..._priceRows(r),
                if (p.priceRules.isEmpty) Text('No prices set yet.', style: AppText.body()),
                VanqButton(
                  label: 'Edit pricing',
                  style: VanqButtonStyle.secondary,
                  onPressed: () => showToast(context, 'Pricing editor – planned for v1.1'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _priceRows(AdminPriceRule r) => [
        InfoRow(r.type == 'PER_KM' ? 'Per km' : 'Per trip · per day', r.rate.format()),
        if (r.driverAddon.sen > 0) InfoRow('Driver add-on · per day', r.driverAddon.format()),
      ];
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return RowsCard(
      children: [
        Text(message, style: AppText.body(color: AppColors.cancelledText)),
        VanqButton(label: 'Try again', style: VanqButtonStyle.secondary, onPressed: onRetry),
      ],
    );
  }
}

class _FleetRow extends StatelessWidget {
  const _FleetRow(this.van, {required this.showDivider});
  final FleetVan van;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: showDivider ? const Border(bottom: BorderSide(color: Color(0xFFE3E7ED))) : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(van.name, style: AppText.body()),
                const SizedBox(height: 2),
                Text(van.detail, style: AppText.caption()),
              ],
            ),
          ),
          StatusBadge.van(van.state),
        ],
      ),
    );
  }
}
