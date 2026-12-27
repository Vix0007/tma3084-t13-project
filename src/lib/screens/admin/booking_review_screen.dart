import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/sample_data.dart' show BookingStatus;
import '../../main.dart';
import '../../models/admin_booking.dart';
import '../../providers/admin_bookings_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import 'admin_booking_view.dart';
import 'assign_van_driver_screen.dart';

/// UI-11 Booking review (FR-20): verify both documents, record the deposit and assign the van and driver.
///
/// BR-06: the database confirms the booking itself when the last of those steps is done, so there is no
/// separate "Confirm" action. This screen reloads after every step and tells the Admin when it happens.
class BookingReviewScreen extends StatefulWidget {
  const BookingReviewScreen({super.key, required this.bookingId});
  final String bookingId;

  @override
  State<BookingReviewScreen> createState() => _BookingReviewScreenState();
}

class _BookingReviewScreenState extends State<BookingReviewScreen> {
  @override
  void initState() {
    super.initState();
    // Fresh data every time the Admin opens a booking.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminBookingsProvider>().refresh(widget.bookingId);
    });
  }

  /// Shows the provider's error, or the "confirmed" message, after an action.
  void _afterAction(AdminBookingsProvider p, bool ok, {String? done}) {
    if (!mounted) return;
    if (!ok) {
      showToast(context, p.actionError ?? 'Could not save. Please try again.');
      return;
    }
    final confirmed = p.takeConfirmedRef();
    if (confirmed != null) {
      showToast(context, 'Booking $confirmed confirmed. The customer is notified.');
    } else if (done != null) {
      showToast(context, done);
    }
  }

  Future<void> _view(AdminBookingsProvider p, AdminDocument doc) async {
    final url = await p.documentUrl(doc);
    if (!mounted) return;
    if (url == null) {
      showToast(context, p.actionError ?? 'Could not open the document.');
      return;
    }
    final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!opened && mounted) showToast(context, 'Could not open the document.');
  }

  Future<void> _reject(AdminBookingsProvider p, AdminBooking b, AdminDocument doc) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectDialog(title: doc.title),
    );
    if (reason == null || !mounted) return;
    final ok = await p.reject(b, doc, reason.isEmpty ? 'Please upload a clearer copy' : reason);
    _afterAction(p, ok, done: 'Customer asked to upload ${doc.title} again');
  }

  Future<void> _receiveDeposit(AdminBookingsProvider p, AdminBooking b) async {
    final amount = AdminBookingsProvider.defaultDeposit.format();
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.bgSurface,
        title: Text('Deposit received?', style: AppText.title()),
        content: Text('Record $amount (bank transfer) as received for ${b.ref}. This cannot be undone here.',
            style: AppText.body()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: AppText.label(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Record', style: AppText.label()),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final ok = await p.receiveDeposit(b);
    _afterAction(p, ok, done: 'Deposit recorded');
  }

  Future<void> _assign(AdminBookingsProvider p, AdminBooking b) async {
    final result = await push<String>(
      context,
      AssignVanDriverScreen(withDriver: b.withDriver, bookingId: b.bookingId),
    );
    if (result == null || !mounted) return;
    await p.refresh(b.bookingId);
    if (!mounted) return;
    final confirmed = p.takeConfirmedRef();
    showToast(
        context, confirmed != null ? 'Booking $confirmed confirmed. The customer is notified.' : 'Saved: $result');
  }

  String _docSubtitle(AdminDocument d) {
    if (d.isVerified) return 'Checked';
    if (d.isRejected) return 'Rejected: ${d.rejectReason ?? 'upload again'}';
    return 'Waiting for your check';
  }

  String _missing(AdminBooking b) {
    final todo = <String>[
      if (!b.docsVerified) 'verify both documents',
      if (!b.depositReceived) 'mark the deposit as received',
      if (!b.assignmentDone) 'assign a driver',
    ];
    return todo.isEmpty ? 'Everything is done.' : 'Still to do: ${todo.join(', ')}.';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminBookingsProvider>();
    final b = p.byId(widget.bookingId);
    if (b == null) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TopBar(title: 'Review booking'),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Booking not found. Go back and open it again.', style: AppText.body()),
              ),
            ],
          ),
        ),
      );
    }
    final closed = b.status == BookingStatus.cancelled || b.status == BookingStatus.completed;
    return Scaffold(
      body: Stack(
        children: [
          ScreenScroll(
            bottomSpace: 250,
            children: [
              const TopBar(title: 'Review booking'),
              RowsCard(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(b.customerLabel, style: AppText.headline()),
                            const SizedBox(height: 2),
                            Text(
                              b.customerPhone == null ? b.ref : '${b.ref} · ${b.customerPhone}',
                              style: AppText.caption(),
                            ),
                          ],
                        ),
                      ),
                      StatusBadge.booking(b.status),
                    ],
                  ),
                  const HDivider(),
                  InfoRow('Van', '${b.vanModel} · ${b.vanPlate}'),
                  InfoRow('Dates', adminDateRange(b)),
                  InfoRow('Rental mode', b.withDriver ? 'With driver' : 'Self-drive'),
                  InfoRow('Destination', b.destination),
                  InfoRow('Pickup', b.pickup),
                  InfoRow('Group size', '${b.groupSize} people'),
                  if (b.withDriver) InfoRow('Driver', b.driverName ?? 'Not assigned yet'),
                  InfoRow('Total', b.quoted.format(), total: true),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    'Documents',
                    hint: 'Opened through a private link. Never shared with drivers.',
                  ),
                  const SizedBox(height: 12),
                  if (b.documents.length < 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('This booking has ${b.documents.length} of 2 documents.',
                          style: AppText.caption(color: AppColors.cancelledText)),
                    ),
                  for (final doc in b.documents) ...[
                    DocReviewRow(
                      title: doc.title,
                      subtitle: _docSubtitle(doc),
                      verified: doc.isVerified,
                      onView: () => _view(p, doc),
                      onVerify: () async {
                        final ok = await p.verify(b, doc);
                        _afterAction(p, ok, done: '${doc.title} verified');
                      },
                      onReject: () => _reject(p, b, doc),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    'Deposit',
                    hint: 'Paid outside the app. Mark it once you have received it.',
                  ),
                  const SizedBox(height: 12),
                  RowsCard(
                    children: [
                      InfoRow('Deposit · bank transfer',
                          (b.depositAmount ?? AdminBookingsProvider.defaultDeposit).format()),
                      if (b.depositReceived)
                        Text('Received', style: AppText.label(color: AppColors.completedText))
                      else
                        VanqCheckbox(
                          label: 'Deposit received',
                          value: false,
                          onChanged: (_) {
                            if (!closed && !p.isBusy) _receiveDeposit(p, b);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          FloatingActionBar(
            children: [
              Text(
                b.status == BookingStatus.confirmed
                    ? 'Confirmed. The customer has been notified.'
                    : closed
                        ? 'This booking is ${b.status.name}.'
                        : '${_missing(b)} The booking confirms itself when all are done.',
                style: AppText.caption(),
              ),
              if (p.isBusy) const LinearProgressIndicator(color: AppColors.brandPrimary),
              VanqButton(
                label: b.assignmentDone && b.withDriver ? 'Change van & driver' : 'Assign van & driver',
                style: VanqButtonStyle.secondary,
                onPressed: closed || p.isBusy ? null : () => _assign(p, b),
              ),
              VanqButton(
                label: b.status == BookingStatus.confirmed ? 'Done' : 'Back to bookings',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog({required this.title});
  final String title;

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.bgSurface,
      title: Text('Reject ${widget.title}?', style: AppText.title()),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Reason, e.g. photo is blurry'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: AppText.label(color: AppColors.textSecondary)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text('Reject', style: AppText.label(color: AppColors.cancelledText)),
        ),
      ],
    );
  }
}
