import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/money.dart';
import '../../data/sample_data.dart' show LedgerEntry;
import '../../providers/earnings_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';

/// UI-07 Earnings – the signed-in driver's own monthly salary (FR-30).
class EarningsScreen extends StatelessWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    final first = services.isDemo ? const YearMonth(2026, 11) : YearMonth.nowMyt();
    return ChangeNotifierProvider(
      create: (_) => EarningsProvider(services.finance, initialMonth: first)..load(),
      child: _EarningsView(first: first),
    );
  }
}

class _EarningsView extends StatelessWidget {
  const _EarningsView({required this.first});
  final YearMonth first;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<EarningsProvider>();
    final e = p.earnings;
    final months = [first, first.previous()];
    final trips = e?.trips ?? const [];
    return ScreenScroll(
      children: [
        PageHeader(overline: '${e?.driverName ?? ''} · Driver', title: 'Earnings'),
        ChipGroup(
          options: [for (final m in months) m.label],
          selected: p.month.label,
          onSelected: (v) => p.load(months.firstWhere((m) => m.label == v)),
        ),
        if (p.errorMessage != null) Text(p.errorMessage!, style: AppText.body(color: AppColors.pendingText)),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${p.month.longLabel} salary', style: AppText.caption()),
              const SizedBox(height: 4),
              Text((e?.amount ?? const Money.zero()).format(),
                  style: AppText.largeTitle(color: AppColors.brandPrimary)),
              const SizedBox(height: 4),
              Text('${trips.length} completed with-driver trips × ${(e?.rate ?? Money.fromRm(150)).format()}',
                  style: AppText.caption()),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Completed trips', style: AppText.headline()),
            const SizedBox(height: 12),
            ListCard(
              children: [
                for (var i = 0; i < trips.length; i++)
                  LedgerRow(
                    LedgerEntry('${trips[i].bookingRef} · ${trips[i].destination}',
                        '${shortMytDate(trips[i].endAt)} · ${trips[i].van}', (e!.rate).format()),
                    showDivider: i < trips.length - 1,
                  ),
              ],
            ),
          ],
        ),
        Text(
          'Only completed with-driver trips with a received deposit count toward salary. '
          'The owner pays salaries outside the app.',
          style: AppText.caption(),
        ),
      ],
    );
  }
}
