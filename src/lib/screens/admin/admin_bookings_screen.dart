import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/admin_bookings_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import 'admin_booking_view.dart';

/// The Bookings tab: every booking, the ones waiting for the Admin first.
class AdminBookingsScreen extends StatelessWidget {
  const AdminBookingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminBookingsProvider>();
    final list = p.sortedForList;
    return ScreenScroll(
      children: [
        const PageHeader(overline: 'Van Sewa Samariang', title: 'Bookings'),
        if (p.loadError != null)
          RowsCard(
            children: [
              Text(p.loadError!, style: AppText.body(color: AppColors.cancelledText)),
              VanqButton(
                label: 'Try again',
                style: VanqButtonStyle.secondary,
                onPressed: () => context.read<AdminBookingsProvider>().load(),
              ),
            ],
          ),
        if (p.isLoading && !p.hasLoaded)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator(color: AppColors.brandPrimary)),
          )
        else if (list.isEmpty && p.loadError == null)
          Text('No bookings yet.', style: AppText.body()),
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          BookingCard(
            adminCardInfo(list[i]),
            onTap: () => openBookingReview(context, list[i].bookingId),
          ),
        ],
      ],
    );
  }
}
