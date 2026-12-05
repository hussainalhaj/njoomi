import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'core/secure_session_storage.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/auth/auth_screens.dart';
import 'features/auth/device_screens.dart';
import 'features/child/child_shell.dart';
import 'features/parent/parent_shell.dart';
import 'features/parent/setup_wizard.dart';
import 'features/welcome/welcome_screen.dart';
import 'l10n/ar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.isConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(localStorage: SecureSessionStorage()),
      debug: false,
    );
  }
  runApp(const ProviderScope(child: NjoomiApp()));
}

class NjoomiApp extends ConsumerWidget {
  const NjoomiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(uiPrefsProvider);
    return MaterialApp(
      title: Ar.appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: prefs.themeMode,
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const StartScreen(),
    );
  }
}

/// The welcome picture on top while the session loads underneath; skip reveals the app.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool welcomed = false;

  @override
  Widget build(BuildContext context) => Stack(children: [
        const RootGate(),
        if (!welcomed) Positioned.fill(child: WelcomeScreen(onDone: () => setState(() => welcomed = true))),
      ]);
}

/// Decides which part of the app to show from the session state.
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});
  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  StreamSubscription<AuthState>? _sub;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(sessionProvider.notifier).bootstrap());
    if (AppConfig.isConfigured) {
      _sub = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
        if (s.event == AuthChangeEvent.signedOut && mounted) {
          final mode = ref.read(sessionProvider).mode;
          if (mode != AppMode.signedOut && mode != AppMode.loading) ref.read(sessionProvider.notifier).bootstrap();
        }
        if (s.event == AuthChangeEvent.passwordRecovery && mounted) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewPasswordScreen()));
        }
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final page = switch (s.mode) {
      AppMode.loading => const SplashScreen(),
      AppMode.unconfigured => const UnconfiguredScreen(),
      AppMode.signedOut => const WelcomeScreen(),
      AppMode.parentSetup => const SetupWizard(),
      AppMode.parent => const ParentShell(),
      AppMode.childPairing => const PairDeviceScreen(),
      AppMode.childPicker => const ProfilePickerScreen(),
      AppMode.child => ChildShell(key: ValueKey(s.childId), childId: s.childId!),
    };
    return AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: page);
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: BrandMark(size: 110)));
}

class UnconfiguredScreen extends StatelessWidget {
  const UnconfiguredScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: EmptyView(
          icon: Icons.settings_suggest_outlined,
          text: 'لم يتم إعداد الخادم في هذه النسخة.\nأعد البناء باستخدام --dart-define-from-file=env/production.json',
        ),
      );
}
