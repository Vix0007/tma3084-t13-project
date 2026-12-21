import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/money.dart';
import '../../data/sample_data.dart' show LedgerEntry;
import '../../providers/finance_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';

/// UI-10 Income & salary (FR-30).
class IncomeSalaryScreen extends StatelessWidget {
  const IncomeSalaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    // Demo data is for November 2026, as in the Figma file.
    final first = services.isDemo ? const YearMonth(2026, 11) : YearMonth.nowMyt();
    return ChangeNotifierProvider(
      create: (_) => FinanceProvider(services.finance, initialMonth: first)..load(),
      child: _IncomeView(first: first),
    );
  }
}

class _IncomeView extends StatelessWidget {
  const _IncomeView({required this.first});
  final YearMonth first;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<FinanceProvider>();
    final months = [first, first.previous()];
    final s = p.summary;
    return ScreenScroll(
      children: [
        const PageHeader(overline: 'Van Sewa Samariang', title: 'Income & salary'),
        ChipGroup(
          options: [for (final m in months) m.label],
          selected: p.month.label,
          onSelected: (v) => p.load(months.firstWhere((m) => m.label == v)),
        ),
        if (p.errorMessage != null) Text(p.errorMessage!, style: AppText.body(color: AppColors.pendingText)),
        RowsCard(
          children: [
            InfoRow('Trip income', s.tripIncome.format()),
            InfoRow('Deposits received', s.depositsReceived.format()),
            InfoRow('Driver salaries', s.driverSalaries.format()),
            const HDivider(),
            InfoRow('Net revenue', s.netRevenue.format(), total: true),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              'Driver salary · ${p.month.label}',
              hint: 'Completed with-driver trips with a received deposit × rate per trip.',
            ),
            const SizedBox(height: 12),
            ListCard(
              footer: VanqButton(
                label: p.isSaving ? 'Saving…' : 'Save salary records',
                style: VanqButtonStyle.secondary,
                onPressed: p.isSaving
                    ? null
                    : () async {
                        final ok = await p.saveSalaries();
                        if (ok && context.mounted) showToast(context, 'Salary records saved');
                      },
              ),
              children: [
                for (var i = 0; i < p.salaries.length; i++)
                  LedgerRow(
                    LedgerEntry(
                      p.salaries[i].driverName,
                      '${p.salaries[i].tripCount} completed trip${p.salaries[i].tripCount == 1 ? '' : 's'}',
                      p.salaries[i].amount.format(),
                    ),
                    showDivider: i < p.salaries.length - 1,
                  ),
              ],
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Income ledger', style: AppText.headline()),
            const SizedBox(height: 12),
            ListCard(
              children: [
                for (var i = 0; i < p.ledger.length; i++)
                  LedgerRow(
                    LedgerEntry(
                      '${p.ledger[i].bookingRef} · ${p.ledger[i].van}',
                      '${shortMytDate(p.ledger[i].endAt)} · Completed · ${p.ledger[i].withDriver ? 'with driver' : 'self-drive'}',
                      p.ledger[i].amount.format(),
                    ),
                    showDivider: i < p.ledger.length - 1,
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
