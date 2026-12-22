import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/formatters.dart';
import '../../data/sample_data.dart';
import '../../models/reservation.dart';
import '../../providers/my_bookings_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import 'upload_summary_screen.dart';

/// UI-06 My bookings – Current / Past, live status (FR-01 AC5: only the customer's own bookings).
///
/// Uses the MyBookingsProvider made by CustomerShell; when shown on its own it makes its own from AppServices.
class MyBookingsScreen extends StatelessWidget {
  const MyBookingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.read<MyBookingsProvider?>() != null) return const _MyBookingsView();
    final services = context.read<AppServices>();
    return ChangeNotifierProvider(
      create: (_) =>
          MyBookingsProvider(services.reservation, services.filePicker, compressor: services.compressor)..start(),
      child: const _MyBookingsView(),
    );
  }
}

class _MyBookingsView extends StatefulWidget {
  const _MyBookingsView();

  @override
  State<_MyBookingsView> createState() => _MyBookingsViewState();
}

class _MyBookingsViewState extends State<_MyBookingsView> {
  String _filter = 'Current';

  @override
  Widget build(BuildContext context) {
    final p = context.watch<MyBookingsProvider>();
    final showCurrent = _filter == 'Current';
    return ScreenScroll(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('My bookings', style: AppText.largeTitle()),
            const SizedBox(height: 4),
            Text('Status updates live — no need to refresh.', style: AppText.body(color: AppColors.textSecondary)),
          ],
        ),
        ChipGroup(
          options: const ['Current', 'Past'],
          selected: _filter,
          onSelected: (v) => setState(() => _filter = v),
        ),
        if (p.isLoading)
          const Center(
              key: Key('bookingsLoading'),
              child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (p.error != null)
          Column(
            children: [
              Text(p.error!, style: AppText.body(color: AppColors.cancelledText)),
              const SizedBox(height: 12),
              VanqButton(label: 'Try again', style: VanqButtonStyle.secondary, onPressed: p.start),
            ],
          )
        else if (showCurrent) ...[
          _list(p, p.current, empty: 'No current bookings. Find a van on Home.'),
          if (p.past.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Past', style: AppText.headline()),
                const SizedBox(height: 12),
                _list(p, p.past, empty: ''),
              ],
            ),
        ] else
          _list(p, p.past, empty: 'No past bookings yet.'),
      ],
    );
  }

  Widget _list(MyBookingsProvider p, List<CustomerBooking> items, {required String empty}) {
    if (items.isEmpty) return Text(empty, style: AppText.caption());
    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          BookingCard(
            toCardInfo(items[i]),
            key: ValueKey(items[i].bookingId),
            onTap: p.busyId == items[i].bookingId ? null : () => _actions(p, items[i]),
          ),
        ],
      ],
    );
  }

  Future<void> _actions(MyBookingsProvider p, CustomerBooking b) async {
    if (b.status == 'COMPLETED') {
      showToast(context, 'Thanks! Rating coming soon');
      return;
    }
    if (!b.canCancel && b.rejectedDocs.isEmpty) return;
    final action = await showModalBottomSheet<Object>(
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
              Text(b.bookingRef, style: AppText.title()),
              const SizedBox(height: 12),
              for (final d in b.rejectedDocs)
                MenuRow(title: 'Upload ${d.type.label} again', onTap: () => Navigator.pop(context, d)),
              if (b.canCancel)
                MenuRow(title: 'Cancel booking', showDivider: false, onTap: () => Navigator.pop(context, 'cancel')),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    String? message;
    if (action is RejectedDoc) {
      final source = await UploadSummaryScreen.chooseSource(context);
      if (source == null || !mounted) return;
      message = await p.uploadAgain(b, action, source) ?? 'Document sent. The owner will check it again.';
    } else if (await _confirmCancel(b)) {
      message = await p.cancel(b) ?? 'Booking ${b.bookingRef} cancelled.';
    }
    if (message != null && mounted) showToast(context, message);
  }

  Future<bool> _confirmCancel(CustomerBooking b) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Cancel ${b.bookingRef}?'),
          content: const Text('The van will be free for other customers. This cannot be undone.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep booking')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel booking')),
          ],
        ),
      ) ??
      false;
}

/// The Figma BookingCard takes the sample `BookingInfo`; fill it from a real booking.
BookingInfo toCardInfo(CustomerBooking b) {
  final status = switch (b.status) {
    'CONFIRMED' => BookingStatus.confirmed,
    'ONGOING' => BookingStatus.ongoing,
    'COMPLETED' => BookingStatus.completed,
    'CANCELLED' => BookingStatus.cancelled,
    _ => BookingStatus.pending,
  };
  final rejected = b.rejectedDocs;
  final note = switch (b.status) {
    'PENDING' when rejected.isNotEmpty =>
      'Action needed: upload your ${rejected.first.type.label} again (${rejected.first.reason})',
    'PENDING' => 'Awaiting document check and deposit',
    'CONFIRMED' => 'Documents verified · Booking confirmed',
    'ONGOING' => 'Trip in progress',
    'COMPLETED' => 'Trip completed · Tap to rate and review',
    _ => 'Cancelled',
  };
  return BookingInfo(
    title: b.vanModel,
    ref: b.bookingRef,
    dates: fmtPeriod(b.start, b.end),
    destination: '${b.destinationName} · ${b.mode.label}',
    note: note,
    status: status,
    alert: rejected.isNotEmpty && b.status == 'PENDING',
  );
}
