import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../providers/my_bookings_provider.dart';
import '../../providers/reservation_provider.dart';
import '../../widgets/vanq_widgets.dart';
import '../shared/profile_screen.dart';
import 'home_screen.dart';
import 'my_bookings_screen.dart';

/// Customer app: Home (UI-02), Bookings (UI-06), Profile.
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  late int _index = widget.initialTab;

  // Made here so the booking flow (pushed routes) and the Bookings tab share them; see SDS 3.3.1.
  late final ReservationProvider _reservation;
  late final MyBookingsProvider _bookings;

  @override
  void initState() {
    super.initState();
    final services = context.read<AppServices>();
    _reservation = ReservationProvider(services.reservation, services.filePicker, compressor: services.compressor);
    _bookings = MyBookingsProvider(services.reservation, services.filePicker, compressor: services.compressor)..start();
  }

  @override
  void dispose() {
    _reservation.dispose();
    _bookings.dispose();
    super.dispose();
  }

  static const _items = [
    NavItem('home', 'Home'),
    NavItem('bookings', 'Bookings'),
    NavItem('profile', 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _reservation),
        ChangeNotifierProvider.value(value: _bookings),
      ],
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            IndexedStack(
              index: _index,
              children: const [
                HomeScreen(),
                MyBookingsScreen(),
                ProfileScreen(data: customerProfile),
              ],
            ),
            GlassBottomNav(
              items: _items,
              index: _index,
              onTap: (i) => setState(() => _index = i),
            ),
          ],
        ),
      ),
    );
  }
}
