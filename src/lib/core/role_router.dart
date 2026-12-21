import 'package:flutter/widgets.dart';

import '../models/app_user.dart';
import '../screens/admin/admin_shell.dart';
import '../screens/customer/customer_shell.dart';
import '../screens/driver/driver_shell.dart';

/// Each role has its own home screen (SDS 3.3 Auth step 4).
class RoleRouter {
  RoleRouter._();

  static Widget homeFor(UserRole role) => switch (role) {
        UserRole.customer => const CustomerShell(), // UI-02
        UserRole.driver => const DriverShell(), // UI-07
        UserRole.admin => const AdminShell(), // UI-08
      };
}
