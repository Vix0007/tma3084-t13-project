import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/role_router.dart';
import '../../main.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';

/// Tourist registration (SDS 3.3 Auth, registerCustomer). Staff accounts are never created here.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _register() async {
    final user = await context.read<AuthProvider>().register(
          fullName: _name.text,
          email: _email.text,
          phone: _phone.text,
          password: _password.text,
        );
    if (user != null && mounted) goTo(context, RoleRouter.homeFor(user.role));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      backgroundColor: AppColors.bgScreen,
      body: ScreenScroll(
        children: [
          const TopBar(title: 'Create an account'),
          VanqTextField(label: 'Full name', hint: 'As on your IC or passport', controller: _name),
          VanqTextField(
              label: 'Email', hint: 'you@example.com', controller: _email, keyboardType: TextInputType.emailAddress),
          VanqTextField(
              label: 'Phone',
              hint: '+60123456789',
              helper: 'The driver uses this to reach you on the trip day',
              controller: _phone,
              keyboardType: TextInputType.phone),
          VanqTextField(
              label: 'Password', hint: 'At least 8 characters', controller: _password, obscure: true),
          Text(
            'VanQ uses your name, email and phone only to manage your rental (PDPA 2010).',
            style: AppText.caption(),
          ),
          if (auth.errorMessage != null)
            Text(auth.errorMessage!, style: AppText.caption(color: AppColors.pendingText)),
          VanqButton(
            label: auth.isLoading ? 'Creating account…' : 'Create account',
            onPressed: auth.isLoading ? null : _register,
          ),
        ],
      ),
    );
  }
}
