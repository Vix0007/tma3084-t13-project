import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/sample_data.dart' show BookingInfo, BookingStatus;
import '../../main.dart';
import '../../models/admin_booking.dart';
import '../../models/trip.dart' show mytDateTime;
import '../../providers/admin_bookings_provider.dart';
import 'booking_review_screen.dart';

/// "28 Nov, 9:00 AM → 30 Nov, 6:00 PM" in Malaysia time.
String adminDateRange(AdminBooking b) => '${mytDateTime(b.startAt)} → ${mytDateTime(b.endAt)}';

/// What the Admin still has to do, as the small note on a booking card.
String adminBookingNote(AdminBooking b) {
  switch (b.status) {
    case BookingStatus.pending:
      final parts = <String>[];
      final rejected = b.documents.where((d) => d.isRejected).length;
      final toVerify = b.documents.where((d) => !d.isVerified && !d.isRejected).length;
      if (b.documents.length < 2) parts.add('documents missing');
      if (toVerify > 0) parts.add('$toVerify document${toVerify == 1 ? '' : 's'} to verify');
      if (rejected > 0) parts.add('$rejected waiting for a new upload');
      if (!b.depositReceived) parts.add('deposit not yet received');
      if (!b.assignmentDone) parts.add('driver not assigned');
      return parts.isEmpty ? 'Ready: confirming…' : parts.join(' · ');
    case BookingStatus.confirmed:
      return b.driverName == null ? 'Confirmed' : 'Confirmed · Driver ${b.driverName}';
    case BookingStatus.ongoing:
      return b.driverName == null ? 'On the road now' : 'On the road now · Driver ${b.driverName}';
    case BookingStatus.completed:
      return 'Trip completed';
    case BookingStatus.cancelled:
      return 'Cancelled';
  }
}

/// The card model used by the shared [BookingCard] widget.
BookingInfo adminCardInfo(AdminBooking b) => BookingInfo(
      title: '${b.customerLabel} · ${b.vanModel}',
      ref: '${b.ref} · ${b.withDriver ? 'With driver' : 'Self-drive'} · ${b.groupSize} people',
      dates: adminDateRange(b),
      destination: b.destination,
      note: adminBookingNote(b),
      status: b.status,
      alert: b.status == BookingStatus.cancelled,
    );

/// Opens UI-11 for one booking. The review screen shares the list's provider so both stay in step.
Future<void> openBookingReview(BuildContext context, String bookingId) {
  final provider = context.read<AdminBookingsProvider>();
  return push(
    context,
    ChangeNotifierProvider<AdminBookingsProvider>.value(
      value: provider,
      child: BookingReviewScreen(bookingId: bookingId),
    ),
  );
}
