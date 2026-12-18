import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/api.dart';
import 'core/biometric.dart';
import 'core/config.dart';
import 'core/secure_session_storage.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/auth/auth_screens.dart';
import 'features/auth/device_screens.dart';
import 'features/auth/invite_screens.dart';
import 'features/child/child_shell.dart';
import 'features/parent/parent_shell.dart';
import 'features/parent/setup_wizard.dart';
import 'features/welcome/welcome_screen.dart';
import 'l10n/ar.dart';
import 'l10n/lang.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.load();
  // Remember a sign-in link from the address before the auth library reads it (UAT NJM-031).
  if (kIsWeb) PendingAuthLink.capture(Uri.base.fragment);
  if (AppConfig.isConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
      authOptions: FlutterAuthClientOptions(localStorage: SecureSessionStorage()),
      debug: false,
    );
  }
  runApp(const ProviderScope(child: NjoomiApp()));
  // Not forcing the web screen-reader tree on (NJM-018 tried that): with it always on, Flutter web
  // sent some taps to the wrong place, e.g. the kids' "My achievements" and "My account" tabs did nothing.
  // Screen-reader users still turn it on with Flutter's own accessibility button.
}

class NjoomiApp extends ConsumerWidget {
  const NjoomiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(uiPrefsProvider);
    final lang = ref.watch(langProvider);
    return MaterialApp(
      // A new key rebuilds every screen in the chosen language; signed-in state lives outside and is kept.
      key: ValueKey('app-$lang'),
      title: Ar.appName,
      debugShowCheckedModeBanner: false,
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: prefs.themeMode,
      builder: (context, child) => Directionality(textDirection: Lang.direction, child: child!),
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
  /// Parent mode on a child's device ends by itself after this long without a touch (UAT NJM-007).
  static const parentModeIdle = Duration(minutes: 5);
  /// On the web (shared iPads, no biometrics) the parent types the password again after this long idle (NJM-008).
  static const webIdleLock = Duration(minutes: 15);

  DateTime _lastTouch = DateTime.now();
  Timer? _idleTimer;
  bool passwordLocked = false;

  /// Known synchronously at launch: the saved session is restored before the first frame.
  late final bool hadSession = AppConfig.isConfigured && Supabase.instance.client.auth.currentSession != null;
  late bool locked = hadSession && !(Supabase.instance.client.auth.currentUser?.isAnonymous ?? true);
  /// While we read the biometric setting at launch, cover the app so nothing flashes.
  late bool checking = locked;
  bool welcomed = false;
  /// After the first launch the intro can be skipped at once (UAT NJM-014); the first time waits 3 seconds.
  bool introSeen = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locked) _checkLockAtLaunch();
    _idleTimer = Timer.periodic(const Duration(seconds: 20), (_) => _checkIdle());
    SharedPreferences.getInstance().then((p) {
      if (mounted && (p.getBool('intro_seen') ?? false)) setState(() => introSeen = true);
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _touched() => _lastTouch = DateTime.now();

  /// Ends parent mode on a child's device, or locks a parent's web session, after a period without touches.
  void _checkIdle({Duration extra = Duration.zero}) {
    if (!mounted) return;
    final s = ref.read(sessionProvider);
    final idle = DateTime.now().difference(_lastTouch) + extra;
    if (s.parkedChildDevice && idle >= parentModeIdle) {
      _lastTouch = DateTime.now();
      ref.read(sessionProvider.notifier).exitParentMode();
      return;
    }
    if (kIsWeb && !passwordLocked && _parentId != null && !s.parkedChildDevice &&
        (s.mode == AppMode.parent || s.mode == AppMode.parentSetup || s.mode == AppMode.inviteOffer) &&
        idle >= webIdleLock) {
      setState(() => passwordLocked = true);
    }
  }

  String? get _parentId {
    if (ref.read(sessionProvider).mode == AppMode.signedOut) return null;
    final u = AppConfig.isConfigured ? Supabase.instance.client.auth.currentUser : null;
    return u == null || u.isAnonymous ? null : u.id;
  }

  Future<void> _checkLockAtLaunch() async {
    final id = _parentId;
    // A parent who signed out is only remembered for biometric sign-in: the sign-in screen asks, not a lock.
    final remembered = await QuickSignIn.read() != null;
    final on = id != null && !remembered && await Biometric.enabled(id) && await Biometric.available();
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
      // Leaving the app ends parent mode on a child's device straight away.
      if (ref.read(sessionProvider).parkedChildDevice) ref.read(sessionProvider.notifier).exitParentMode();
    } else if (state == AppLifecycleState.resumed) {
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      _checkIdle(extra: away);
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
        title: Text(tr('تفعيل الدخول بالبصمة؟', 'Turn on biometric sign-in?')),
        content: Text(tr('افتح نجومي ببصمة الإصبع أو الوجه بدلاً من كتابة كلمة المرور في كل مرة. '
            'يمكنك تغيير ذلك لاحقاً من الإعدادات.', 'Open NJOOMI with your fingerprint or face instead of typing your password every time. You can change this later in Settings.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('ليس الآن', 'Not now'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('تفعيل', 'Turn on'))),
        ],
      ),
    );
    if (yes == true) {
      // Confirm with the phone's own check before turning it on.
      final ok = await Biometric.authenticate(tr('أكّد هويتك لتفعيل الدخول بالبصمة', 'Confirm it is you to turn on biometric sign-in'));
      await Biometric.setEnabled(id, ok);
      if (mounted) toast(context, ok ? tr('تم تفعيل الدخول بالبصمة', 'Biometric sign-in is on') : tr('لم يتم التفعيل', 'Not turned on'), error: !ok);
    } else {
      await Biometric.setEnabled(id, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(sessionProvider.select((s) => s.mode));
    ref.listen<AppMode>(sessionProvider.select((s) => s.mode), (prev, next) {
      final c = ref.read(sessionProvider.notifier);
      _lastTouch = DateTime.now();
      if (next == AppMode.signedOut) {
        // Forget everything about the previous account so the next sign-in starts clean.
        ref.invalidate(familyProvider);
        ref.invalidate(childDataProvider);
        setState(() {
          locked = false;
          checking = false;
          passwordLocked = false;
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
    final lockShown = !showIntro && (checking || locked || passwordLocked);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _touched(),
      child: Stack(fit: StackFit.expand, children: [
        // While a lock or the intro covers the app, the app underneath is hidden from screen readers
        // and taps (UAT NJM-011); it stays alive so nothing reloads after unlocking.
        Visibility(
          visible: !showIntro && !lockShown,
          maintainState: true,
          maintainAnimation: true,
          child: const RootGate(),
        ),
        if (showIntro)
          Positioned.fill(
            child: NjoomiIntro(
              key: ValueKey(introSeen),
              skipDelay: introSeen ? Duration.zero : const Duration(seconds: 3),
              onDone: () {
                setState(() {
                  welcomed = true;
                  introSeen = true;
                });
                SharedPreferences.getInstance().then((p) => p.setBool('intro_seen', true));
              },
            ),
          ),
        if (checking && !showIntro) const Positioned.fill(child: SplashScreen()),
        if (locked && !checking && !showIntro)
          Positioned.fill(child: BiometricLock(onUnlocked: () => setState(() => locked = false))),
        if (passwordLocked && !locked && !checking && !showIntro)
          Positioned.fill(child: PasswordLock(onUnlocked: () => setState(() {
            passwordLocked = false;
            _lastTouch = DateTime.now();
          }))),
      ]),
    );
  }
}

/// Web lock after a long idle time: the signed-in parent types their password again (or signs out).
class PasswordLock extends ConsumerStatefulWidget {
  const PasswordLock({super.key, required this.onUnlocked});
  final VoidCallback onUnlocked;
  @override
  ConsumerState<PasswordLock> createState() => _PasswordLockState();
}

class _PasswordLockState extends ConsumerState<PasswordLock> {
  final _pass = TextEditingController();
  bool _busy = false, _obscure = true;

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final email = Supabase.instance.client.auth.currentUser?.email;
    if (email == null || _pass.text.isEmpty) return;
    setState(() => _busy = true);
    final ok = await guard(context, () async {
      try {
        await Supabase.instance.client.auth.signInWithPassword(email: email, password: _pass.text);
      } catch (e) {
        throw mapError(e);
      }
      return true;
    });
    _pass.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const BrandMark(size: 80),
                const SizedBox(height: 20),
                Text(tr('لحماية بيانات الأطفال على الأجهزة المشتركة، أدخل كلمة المرور للمتابعة.', 'To protect children\'s data on shared devices, enter your password to continue.'),
                    textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(email, textAlign: TextAlign.center, textDirection: TextDirection.ltr,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 18),
                TextField(
                  controller: _pass,
                  obscureText: _obscure,
                  autofocus: true,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: Ar.password,
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? tr('إظهار', 'Show') : tr('إخفاء', 'Hide'),
                      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => _unlock(),
                ),
                const SizedBox(height: 18),
                FilledButton(onPressed: _busy ? null : _unlock, child: Text(tr('متابعة', 'Continue'))),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).signOut(),
                  child: Text(tr('تسجيل الخروج', 'Sign out')),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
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
    final ok = await Biometric.authenticate(tr('افتح نجومي', 'Unlock NJOOMI'));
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
                  label: Text(tr('الدخول بالبصمة', 'Biometric sign-in'), style: TextStyle(fontSize: 18)),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () async {
                    await ref.read(sessionProvider.notifier).signOut();
                    widget.onUnlocked();
                  },
                  child: Text(tr('الدخول بكلمة المرور بدلاً من ذلك', 'Use my password instead')),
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
    Future.microtask(() async {
      await ref.read(sessionProvider.notifier).bootstrap();
      await _offerLinkSwitch();
    });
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

  /// An invitation link opened while someone else is signed in on this device: ask before switching accounts.
  Future<void> _offerLinkSwitch() async {
    final link = PendingAuthLink.current;
    PendingAuthLink.current = null;
    if (link == null || !mounted) return;
    final auth = Supabase.instance.client.auth;
    final cur = auth.currentUser;
    if (cur?.id == link.userId) return;
    if (cur != null) {
      final who = cur.isAnonymous ? tr('جهاز طفل مرتبط', 'a linked child device') : (cur.email ?? tr('حساب آخر', 'another account'));
      final ok = await confirmDialog(context, tr('التبديل إلى ${link.email}؟', 'Switch to ${link.email}?'),
          tr('فتحت رابطاً لحساب ${link.email}، وهذا الجهاز مسجّل الآن باسم $who. '
          'عند التبديل يُسجَّل خروج $who من هذا الجهاز.', 'You opened a link for ${link.email}, and this device is signed in as $who. Switching signs $who out of this device.'),
          ok: tr('التبديل', 'Switch'));
      if (!ok || !mounted) return;
    }
    try {
      await auth.setSession(link.refreshToken);
    } catch (_) {
      if (mounted) toast(context, tr('انتهت صلاحية الرابط. اطلب من ولي الأمر إرسال الدعوة مرة أخرى.', 'The link has expired. Ask the parent to send the invitation again.'), error: true);
      return;
    }
    _askedInvitePassword = false;
    await ref.read(sessionProvider.notifier).bootstrap();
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
      AppMode.parentSetup when s.removedFrom != null => RemovedNoticeScreen(familyName: s.removedFrom!),
      AppMode.parentSetup => const SetupWizard(),
      AppMode.inviteOffer => const InviteOfferScreen(),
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
  Widget build(BuildContext context) => Scaffold(
        body: EmptyView(
          icon: Icons.settings_suggest_outlined,
          text: tr('لم يتم إعداد الخادم في هذه النسخة.\nأعد البناء باستخدام --dart-define-from-file=env/production.json', 'The server is not set up in this build.\nRebuild with --dart-define-from-file=env/production.json'),
        ),
      );
}
