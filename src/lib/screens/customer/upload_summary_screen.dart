import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../main.dart';
import '../../models/reservation.dart';
import '../../providers/reservation_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import 'booking_submitted_screen.dart';

/// UI-04 Upload + summary (FR-03 document upload, FR-01 step 5 submit).
class UploadSummaryScreen extends StatelessWidget {
  const UploadSummaryScreen({super.key});

  /// Camera or Files (FR-03 step 2).
  static Future<DocSource?> chooseSource(BuildContext context) => showModalBottomSheet<DocSource>(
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
                Text('Add document', style: AppText.title()),
                const SizedBox(height: 12),
                MenuRow(title: 'Take photo', onTap: () => Navigator.pop(context, DocSource.camera)),
                MenuRow(
                  title: 'Choose file',
                  showDivider: false,
                  onTap: () => Navigator.pop(context, DocSource.files),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> _attach(BuildContext context, ReservationProvider p, DocType type) async {
    final d = p.docs[type]!;
    if (d.state == UploadState.failed) return p.retry(type);
    final source = await chooseSource(context);
    if (source != null) await p.attachDocument(type, source);
  }

  Future<void> _submit(BuildContext context, ReservationProvider p) async {
    final result = await p.submit();
    if (result == null || !context.mounted) return;
    goTo(
      context,
      BookingSubmittedScreen(
        booking: result,
        vanModel: p.van!.model,
        period: p.searchedPeriod!,
      ),
    );
  }

  Widget _tile(BuildContext context, ReservationProvider p, DocType type) {
    final d = p.docs[type]!;
    final detail = switch (d.state) {
      UploadState.uploading => 'Uploading ${d.fileName}…',
      UploadState.failed => d.error,
      UploadState.uploaded => d.error ?? '${d.fileName} · ${fmtFileSize(d.sizeBytes)} · Uploaded',
      UploadState.empty => d.error,
    };
    final tile = UploadTile(
      key: Key('upload_${type.fileStem}'),
      title: type.label,
      uploaded: d.state == UploadState.uploaded,
      fileName: d.fileName ?? '',
      detail: detail,
      actionLabel: d.state == UploadState.failed ? 'Retry' : null,
      onTap: d.state == UploadState.uploading || p.isSubmitting ? null : () => _attach(context, p, type),
    );
    if (d.state != UploadState.uploading) return tile;
    // Indeterminate: the Storage SDK reports when the upload ends, not the bytes sent (SDS A4).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [tile, const SizedBox(height: 4), LinearProgressIndicator(semanticsLabel: 'Uploading ${type.label}')],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ReservationProvider>();
    final period = p.searchedPeriod!;
    return Scaffold(
      body: Stack(
        children: [
          ScreenScroll(
            bottomSpace: 210,
            children: [
              const TopBar(title: 'Documents & summary'),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Upload documents', style: AppText.headline()),
                  const SizedBox(height: 12),
                  Text(
                    'Your IC (Malaysian) or passport (foreign tourist) and the signed rental form. JPG, PNG or PDF, max 5 MB each.',
                    style: AppText.caption(),
                  ),
                  const SizedBox(height: 12),
                  _tile(context, p, DocType.icPassport),
                  const SizedBox(height: 12),
                  _tile(context, p, DocType.rentalForm),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => showToast(context, 'Download coming soon. Ask Van Sewa Samariang for a blank form.'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.download_rounded, size: 16, color: AppColors.brandPrimary),
                        const SizedBox(width: 6),
                        Text('Download blank rental form', style: AppText.label(color: AppColors.brandPrimary)),
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Booking summary', style: AppText.headline()),
                  const SizedBox(height: 12),
                  RowsCard(
                    children: [
                      InfoRow('Van', p.van!.model),
                      InfoRow('Dates', fmtDayRange(period.start, period.end)),
                      InfoRow('Rental mode', p.mode.label),
                      InfoRow('Destination', p.destination?.name ?? ''),
                      InfoRow('Pickup', p.pickup),
                      InfoRow('Group size', '${p.searchedGroup} people'),
                      const HDivider(),
                      InfoRow('Van rental · ${period.days} ${period.days == 1 ? 'day' : 'days'}', p.vanCharge.format()),
                      InfoRow('Driver fee', p.driverFee.format()),
                      InfoRow('Estimated total', p.estimate.format(), total: true),
                      Text(
                        'Deposit and payment are made outside the app (cash or bank transfer).',
                        style: AppText.caption(),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          FloatingActionBar(
            children: [
              if (p.submitError != null)
                Text(p.submitError!, key: const Key('submitError'), style: AppText.caption(color: AppColors.cancelledText))
              else
                Text(
                  p.docsReady
                      ? 'Your documents are ready. The owner will check them and confirm your booking.'
                      : 'Upload both documents to submit your booking.',
                  style: AppText.caption(),
                ),
              VanqButton(
                label: p.isSubmitting ? 'Sending…' : 'Submit booking',
                onPressed: p.canSubmit ? () => _submit(context, p) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
