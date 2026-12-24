import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/role_router.dart';
import '../../main.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/vanq_widgets.dart';
import '../admin/admin_shell.dart';
import '../customer/customer_shell.dart';
import '../driver/driver_shell.dart';
import 'register_screen.dart';

/// UI-01 Login
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _demo => context.read<AppServices>().isDemo;

  Future<void> _signIn() async {
    if (_demo) {
      // Demo mode (no Supabase settings): any sign-in goes to the customer app.
      goTo(context, const CustomerShell());
      return;
    }
    final user =
        await context.read<AuthProvider>().signIn(_email.text, _password.text);
    if (user != null && mounted) goTo(context, RoleRouter.homeFor(user.role));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgScreen,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Figma: logo starts 96px from the top. SafeArea already adds the
            // status bar on a phone; in a browser it adds nothing.
            final top =
                (96 - MediaQuery.paddingOf(context).top).clamp(72.0, 96.0);
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, top, 20, 40),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - top - 40)
                        .clamp(0.0, double.infinity)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const VanqLogo(),
                        const SizedBox(height: 24),
                        Text('Welcome to VanQ', style: AppText.largeTitle()),
                        const SizedBox(height: 8),
                        Text('Book a van for your Sarawak trip in minutes',
                            style:
                                AppText.body(color: AppColors.textSecondary)),
                        const SizedBox(height: 24),
                        VanqTextField(
                          label: 'Email',
                          hint: 'you@example.com',
                          helper: "We'll send your booking updates here",
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                        ),
                        const SizedBox(height: 24),
                        VanqTextField(
                          label: 'Password',
                          hint: 'Enter your password',
                          helper: 'At least 8 characters',
                          controller: _password,
                          obscure: true,
                        ),
                        if (!_demo) ...[
                          Builder(builder: (context) {
                            final auth = context.watch<AuthProvider>();
                            if (auth.errorMessage == null) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(auth.errorMessage!,
                                  style: AppText.caption(
                                      color: AppColors.pendingText)),
                            );
                          }),
                        ],
                        const SizedBox(height: 24),
                        Builder(builder: (context) {
                          final loading =
                              !_demo && context.watch<AuthProvider>().isLoading;
                          return VanqButton(
                              label: loading ? 'Signing inâ€¦' : 'Sign In',
                              onPressed: loading ? null : _signIn);
                        }),
                        const SizedBox(height: 24),
                        VanqButton(
                          label: 'New here? Create an account',
                          style: VanqButtonStyle.text,
                          onPressed: () => _demo
                              ? showToast(
                                  context, 'Sign-up needs the Supabase backend')
                              : push(context, const RegisterScreen()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    if (_demo)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Prototype demo â€“ sign in as:',
                              style: AppText.caption()),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              VanqButton(
                                label: 'Customer',
                                style: VanqButtonStyle.secondary,
                                horizontalPadding: 12,
                                onPressed: () =>
                                    goTo(context, const CustomerShell()),
                              ),
                              VanqButton(
                                label: 'Driver',
                                style: VanqButtonStyle.secondary,
                                horizontalPadding: 12,
                                onPressed: () =>
                                    goTo(context, const DriverShell()),
                              ),
                              VanqButton(
                                label: 'Admin',
                                style: VanqButtonStyle.secondary,
                                horizontalPadding: 12,
                                onPressed: () =>
                                    goTo(context, const AdminShell()),
                              ),
                            ],
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
