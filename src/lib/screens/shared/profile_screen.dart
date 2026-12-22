import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../main.dart';
import '../../models/app_user.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import '../auth/login_screen.dart';

class ProfileData {
  const ProfileData({
    required this.initials,
    required this.name,
    required this.contact,
    required this.role,
    required this.settings,
  });

  final String initials;
  final String name;
  final String contact;
  final String role;

  /// (title, value) pairs for the Menu Rows.
  final List<(String, String)> settings;

  /// The signed-in user's own name and contact, keeping this role's label and menu.
  ProfileData forUser(AppUser user) {
    final shownName = user.fullName.trim().isEmpty ? user.email : user.fullName.trim();
    final phone = user.phone?.trim() ?? '';
    return ProfileData(
      initials: initialsOf(shownName),
      name: shownName,
      contact: phone.isEmpty ? user.email : '${user.email} · $phone',
      role: role,
      settings: settings,
    );
  }
}

/// The signed-in user's name for greetings and avatars; [sample] is kept in demo mode (no sign-in).
String signedInName(BuildContext context, {required String sample}) {
  final user = context.watch<AuthProvider?>()?.user;
  if (user == null) return sample;
  return user.fullName.trim().isEmpty ? user.email : user.fullName.trim();
}

/// First letters of the first two words, e.g. "Rahman bin Ali" -> "RB", "Rahman" -> "RA".
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) {
    final w = words.first;
    return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}

const customerProfile = ProfileData(
  initials: 'MI',
  name: 'Muhammad Izzat',
  contact: 'izzat@example.com · 012-345 6789',
  role: 'Tourist',
  settings: [
    ('Personal details', 'Name, phone, IC'),
    ('Notifications', 'On'),
    ('Help & user guide', ''),
    ('Privacy & data', 'PDPA 2010'),
  ],
);

const driverProfile = ProfileData(
  initials: 'AH',
  name: 'Ahmad bin Hassan',
  contact: 'ahmad@vansewa.my · 013-555 2468',
  role: 'Driver',
  settings: [
    ('Personal details', 'Name, phone'),
    ('New trip alerts', 'On'),
    ('Salary records', 'Nov 2026'),
    ('Help & user guide', ''),
  ],
);

const adminProfile = ProfileData(
  initials: 'SB',
  name: 'Saie Bin Kip',
  contact: 'Van Sewa Samariang · 019-876 5432',
  role: 'Owner · Admin',
  settings: [
    ('Business details', 'Van Sewa Samariang'),
    ('Drivers & vans', '2 drivers · 4 vans'),
    ('Pricing rules', '3 rates'),
    ('Notifications', 'On'),
  ],
);

/// Profile – Customer / Driver / Admin.
/// [data] is the role's design content; when someone is signed in, their own name and contact replace
/// the sample person (demo mode has no AuthProvider and keeps the sample).
/// [showBack] is true for Admin (opened from the dashboard avatar).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.data, this.showBack = false});
  final ProfileData data;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider?>()?.user;
    final data = user == null ? this.data : this.data.forUser(user);
    final body = ScreenScroll(
      bottomSpace: showBack ? 40 : 120,
      children: [
        if (showBack)
          const TopBar(title: 'Profile')
        else
          Text('Profile', style: AppText.largeTitle()),
        ProfileCard(
          initials: data.initials,
          name: data.name,
          contact: data.contact,
          role: data.role,
        ),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < data.settings.length; i++)
                MenuRow(
                  title: data.settings[i].$1,
                  value: data.settings[i].$2,
                  showDivider: i < data.settings.length - 1,
                  onTap: () => showToast(context, '${data.settings[i].$1} – coming soon'),
                ),
            ],
          ),
        ),
        VanqButton(
          label: 'Log out',
          style: VanqButtonStyle.secondary,
          onPressed: () async {
            final services = context.read<AppServices>();
            if (!services.isDemo) await context.read<AuthProvider>().signOut();
            if (context.mounted) goTo(context, const LoginScreen());
          },
        ),
        Text('VanQ v1.0.0 · Team MLM (T13)', style: AppText.caption()),
      ],
    );

    return showBack ? Scaffold(body: body) : body;
  }
}
