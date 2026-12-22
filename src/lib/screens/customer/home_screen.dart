import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/formatters.dart';
import '../../data/sample_data.dart' as sample;
import '../../main.dart';
import '../../models/reservation.dart';
import '../../providers/reservation_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import '../shared/profile_screen.dart';
import 'booking_form_screen.dart';

/// UI-02 Home – search card + available vans (FR-01 steps 1–3).
///
/// Uses the ReservationProvider made by CustomerShell, so the draft carries on to UI-03 and UI-04. When shown on
/// its own (e.g. in a test) it makes its own from AppServices.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.read<ReservationProvider?>() != null) return const _HomeView();
    final services = context.read<AppServices>();
    return ChangeNotifierProvider(
      create: (_) => ReservationProvider(services.reservation, services.filePicker, compressor: services.compressor),
      child: const _HomeView(),
    );
  }
}

class _HomeView extends StatefulWidget {
  const _HomeView();

  @override
  State<_HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<_HomeView> {
  final _pickup = TextEditingController();
  final _return = TextEditingController();
  final _group = TextEditingController();

  @override
  void initState() {
    super.initState();
    final p = context.read<ReservationProvider>();
    _pickup.text = fmtDayTime(p.start);
    _return.text = fmtDayTime(p.end);
    _group.text = '${p.groupSize}';
    // First search with the default dates, so the list is not empty when Home opens.
    if (p.searchedPeriod == null) WidgetsBinding.instance.addPostFrameCallback((_) => p.search());
  }

  @override
  void dispose() {
    _pickup.dispose();
    _return.dispose();
    _group.dispose();
    super.dispose();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good Morning';
    if (h < 18) return 'Good Afternoon';
    return 'Good Evening';
  }

  /// Picks a date and time in Malaysia time (CI-03), whatever time zone the phone is set to.
  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final now = toMyt(DateTime.now());
    final shown = toMyt(initial);
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(shown.year, shown.month, shown.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: shown.hour, minute: shown.minute));
    if (time == null) return null;
    return fromMyt(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _editStart(ReservationProvider p) async {
    final t = await _pickDateTime(p.start);
    if (t == null) return;
    p.setStart(t);
    _pickup.text = fmtDayTime(p.start);
    _return.text = fmtDayTime(p.end);
  }

  Future<void> _editEnd(ReservationProvider p) async {
    final t = await _pickDateTime(p.end);
    if (t == null) return;
    p.setEnd(t);
    _return.text = fmtDayTime(p.end);
  }

  void _search(ReservationProvider p) {
    FocusScope.of(context).unfocus();
    p.setGroupSize(int.tryParse(_group.text.replaceAll(RegExp(r'[^0-9]'), '')));
    p.search();
  }

  void _open(ReservationProvider p, VanChoice v) {
    p.selectVan(v);
    push(context, ChangeNotifierProvider.value(value: p, child: const BookingFormScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ReservationProvider>();
    final period = p.searchedPeriod;
    return ScreenScroll(
      children: [
        PageHeader(
            overline: '$_greeting, ${signedInName(context, sample: 'Izzat')}', title: 'Where to next?'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: VanqTextField(
                      key: const Key('pickupField'),
                      label: 'Pickup',
                      hint: 'Pick date & time',
                      helper: 'At least 24h ahead',
                      controller: _pickup,
                      readOnly: true,
                      onTap: () => _editStart(p),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: VanqTextField(
                      key: const Key('returnField'),
                      label: 'Return',
                      hint: 'Pick date & time',
                      helper: '1 to 14 days',
                      controller: _return,
                      readOnly: true,
                      onTap: () => _editEnd(p),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              VanqTextField(
                key: const Key('groupField'),
                label: 'Group size',
                hint: '8',
                helper: 'Our vans seat up to 18',
                controller: _group,
                keyboardType: TextInputType.number,
              ),
              if (p.searchError != null) ...[
                const SizedBox(height: 12),
                Text(p.searchError!,
                    key: const Key('searchError'), style: AppText.caption(color: AppColors.cancelledText)),
              ],
              const SizedBox(height: 16),
              VanqButton(
                label: p.isSearching ? 'Checking…' : 'Check availability',
                onPressed: p.isSearching ? null : () => _search(p),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Available vans', style: AppText.headline()),
            const SizedBox(height: 4),
            if (period != null)
              Text(
                '${fmtDayRange(period.start, period.end)} · ${p.searchedGroup} '
                '${p.searchedGroup == 1 ? 'person' : 'people'} · ${p.freeCount} of ${p.vans.length} vans free',
                style: AppText.caption(),
              ),
          ],
        ),
        if (p.isSearching && p.vans.isEmpty)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else
          Column(
            children: [
              for (var i = 0; i < p.vans.length; i++) ...[
                if (i > 0) const SizedBox(height: 16),
                VanCard(
                  _cardVan(p.vans[i], p.rule),
                  key: ValueKey(p.vans[i].vanId),
                  priceUnit: 'per day',
                  onTap: () => _open(p, p.vans[i]),
                ),
              ],
            ],
          ),
      ],
    );
  }

  /// The Figma VanCard takes the sample `Van`; fill it from the database row.
  sample.Van _cardVan(VanChoice v, PriceRule? rule) => sample.Van(
        model: v.model,
        plate: v.plateNo,
        seats: v.seats >= 18 ? 'Up to 18 seats' : '${v.seats} seats',
        price: (rule?.rate.sen ?? 0) / 100,
        image: v.model.toLowerCase().contains('foton') ? 'assets/images/van_foton.png' : 'assets/images/van_hiace.png',
        state: v.isFree ? sample.VanState.available : sample.VanState.booked,
      );
}
