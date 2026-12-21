import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/api_error_mapper.dart';
import 'core/app_config.dart';
import 'core/app_services.dart';
import 'core/role_router.dart';
import 'core/secure_local_storage.dart';
import 'providers/auth_provider.dart';
import 'screens/auth/login_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  ));
  if (AppConfig.isConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
    );
    AppServices.instance = AppServices.supabase(Supabase.instance.client);
  }
  runApp(const VanqApp());
}

final navigatorKey = GlobalKey<NavigatorState>();

class VanqApp extends StatelessWidget {
  const VanqApp({super.key, this.services});

  /// Tests can pass their own fakes; otherwise [AppServices.instance].
  final AppServices? services;

  @override
  Widget build(BuildContext context) {
    final s = services ?? AppServices.instance;
    final app = MaterialApp(
      title: 'VanQ',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.light,
      home: s.isDemo ? const LoginScreen() : const _StartupGate(),
    );
    return MultiProvider(
      providers: [
        Provider<AppServices>.value(value: s),
        if (s.auth != null)
          ChangeNotifierProvider<AuthProvider>(create: (_) {
            final auth = AuthProvider(s.auth!);
            ApiErrorMapper.onSessionExpired = () {
              auth.expireSession();
              navigatorKey.currentState?.pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (_) => false,
              );
            };
            return auth;
          }),
      ],
      child: app,
    );
  }
}

/// Restores a saved session and opens the right home screen, or UI-01.
class _StartupGate extends StatefulWidget {
  const _StartupGate();

  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final auth = context.read<AuthProvider>();
      final ok = await auth.restore();
      if (!mounted) return;
      goTo(context, ok ? RoleRouter.homeFor(auth.user!.role) : const LoginScreen());
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// Replaces the whole navigation stack (used for sign in / log out).
void goTo(BuildContext context, Widget screen) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => screen),
    (_) => false,
  );
}

/// Pushes a screen on top of the current one.
Future<T?> push<T>(BuildContext context, Widget screen) {
  return Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));
}
