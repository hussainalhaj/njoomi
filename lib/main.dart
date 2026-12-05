import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/biometric.dart';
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

/// Startup layers on top of the app itself:
///  * the welcome picture, only while nobody is signed in (never for a signed-in parent or child device);
///  * the biometric lock, for parents who turned it on, at launch and after a while in the background.
class StartScreen extends ConsumerStatefulWidget {
  const StartScreen({super.key});
  @override
  ConsumerState<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends ConsumerState<StartScreen> with WidgetsBindingObserver {
  static const relockAfter = Duration(minutes: 1);

  /// Known synchronously at launch: the saved session is restored before the first frame.
  late final bool hadSession = AppConfig.isConfigured && Supabase.instance.client.auth.currentSession != null;
  late bool locked = hadSession && !(Supabase.instance.client.auth.currentUser?.isAnonymous ?? true);
  /// While we read the biometric setting at launch, cover the app so nothing flashes.
  late bool checking = locked;
  bool welcomed = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locked) _checkLockAtLaunch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String? get _parentId {
    final u = AppConfig.isConfigured ? Supabase.instance.client.auth.currentUser : null;
    return u == null || u.isAnonymous ? null : u.id;
  }

  Future<void> _checkLockAtLaunch() async {
    final id = _parentId;
    final on = id != null && await Biometric.enabled(id) && await Biometric.available();
    if (!mounted) return;
    setState(() {
      locked = on;
      checking = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      final id = _parentId;
      if (id != null && away >= relockAfter && !locked) {
        Biometric.enabled(id).then((on) {
          if (on && mounted) setState(() => locked = true);
        });
      }
    }
  }

  Future<void> _offerBiometrics() async {
    final id = _parentId;
    if (id == null || await Biometric.asked(id) || !await Biometric.available() || !mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 48),
        title: const Text('تفعيل الدخول بالبصمة؟'),
        content: const Text('افتح نجومي ببصمة الإصبع أو الوجه بدلاً من كتابة كلمة المرور في كل مرة. '
            'يمكنك تغيير ذلك لاحقاً من الإعدادات.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('ليس الآن')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تفعيل')),
        ],
      ),
    );
    if (yes == true) {
      // Confirm with the phone's own check before turning it on.
      final ok = await Biometric.authenticate('أكّد هويتك لتفعيل الدخول بالبصمة');
      await Biometric.setEnabled(id, ok);
      if (mounted) toast(context, ok ? 'تم تفعيل الدخول بالبصمة' : 'لم يتم التفعيل', error: !ok);
    } else {
      await Biometric.setEnabled(id, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(sessionProvider.select((s) => s.mode));
    ref.listen<AppMode>(sessionProvider.select((s) => s.mode), (prev, next) {
      final c = ref.read(sessionProvider.notifier);
      if (next == AppMode.signedOut) {
        // Forget everything about the previous account so the next sign-in starts clean.
        ref.invalidate(familyProvider);
        ref.invalidate(childDataProvider);
        setState(() {
          locked = false;
          checking = false;
          // Signed out or session expired: greet again (not on the first check at launch).
          if (prev != AppMode.loading && prev != AppMode.signedOut) welcomed = false;
        });
      }
      if ((next == AppMode.parent || next == AppMode.parentSetup) && c.justSignedIn) {
        c.justSignedIn = false;
        Future.delayed(const Duration(milliseconds: 600), _offerBiometrics);
      }
    });
    final signedIn = mode != AppMode.signedOut && mode != AppMode.unconfigured && !(mode == AppMode.loading && !hadSession);
    final showIntro = !welcomed && !signedIn;
    return Stack(fit: StackFit.expand, children: [
      const RootGate(),
      if (showIntro) Positioned.fill(child: NjoomiIntro(onDone: () => setState(() => welcomed = true))),
      if (checking && !showIntro) const Positioned.fill(child: SplashScreen()),
      if (locked && !checking && !showIntro)
        Positioned.fill(child: BiometricLock(onUnlocked: () => setState(() => locked = false))),
    ]);
  }
}

/// Full-screen lock that asks for the phone's biometric check; the password route signs out.
class BiometricLock extends ConsumerStatefulWidget {
  const BiometricLock({super.key, required this.onUnlocked});
  final VoidCallback onUnlocked;
  @override
  ConsumerState<BiometricLock> createState() => _BiometricLockState();
}

class _BiometricLockState extends ConsumerState<BiometricLock> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (busy) return;
    setState(() => busy = true);
    final ok = await Biometric.authenticate('افتح نجومي');
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const BrandMark(size: 96),
                const SizedBox(height: 32),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(240, 56)),
                  onPressed: busy ? null : _unlock,
                  icon: const Icon(Icons.fingerprint, size: 30),
                  label: const Text('الدخول بالبصمة', style: TextStyle(fontSize: 18)),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () async {
                    await ref.read(sessionProvider.notifier).signOut();
                    widget.onUnlocked();
                  },
                  child: const Text('الدخول بكلمة المرور بدلاً من ذلك'),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Decides which part of the app to show from the session state.
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});
  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  StreamSubscription<AuthState>? _sub;
  bool _askedInvitePassword = false;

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
        // Opened an email invitation: ask once for a password, then continue into the family.
        if ((s.event == AuthChangeEvent.initialSession || s.event == AuthChangeEvent.signedIn) && mounted &&
            !_askedInvitePassword && ref.read(sessionProvider.notifier).needsInvitePassword) {
          _askedInvitePassword = true;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            await ref.read(sessionProvider.notifier).bootstrap();
            if (!mounted) return;
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewPasswordScreen(invited: true)));
          });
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
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      // Fill the whole screen; the default switcher layout lets pages shrink to their content on wide screens.
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
      child: page,
    );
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
