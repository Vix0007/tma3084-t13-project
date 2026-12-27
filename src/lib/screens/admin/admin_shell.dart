import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../providers/admin_bookings_provider.dart';
import '../../widgets/vanq_widgets.dart';
import 'admin_bookings_screen.dart';
import 'admin_dashboard_screen.dart';
import 'income_salary_screen.dart';

/// Admin app: Dashboard (UI-08), Bookings (live list, opens UI-11), Income (UI-10).
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0; // 0 = Dashboard, 1 = Bookings, 2 = Income

  static const _items = [
    NavItem('dashboard', 'Dashboard'),
    NavItem('bookings', 'Bookings'),
    NavItem('wallet', 'Income'),
  ];

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    return ChangeNotifierProvider(
      create: (_) => AdminBookingsProvider(services.adminBookings, services.finance)..load(),
      child: Builder(
        builder: (context) => Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              IndexedStack(
                index: _index,
                children: const [
                  AdminDashboardScreen(),
                  AdminBookingsScreen(),
                  IncomeSalaryScreen(),
                ],
              ),
              GlassBottomNav(
                items: _items,
                index: _index,
                onTap: (i) {
                  // Reload the list whenever the Admin comes back to a booking tab.
                  if (i != 2 && i != _index) context.read<AdminBookingsProvider>().load();
                  setState(() => _index = i);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
