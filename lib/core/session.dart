import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'biometric.dart';
import 'google_auth.dart';
import 'config.dart';
import 'offline.dart';
import 'reminders.dart';
import 'secure_session_storage.dart';
import '../l10n/lang.dart';

enum AppMode { loading, unconfigured, signedOut, parentSetup, inviteOffer, parent, childPairing, childPicker, child }

class SessionState {
  const SessionState(this.mode,
      {this.childId, this.profiles = const [], this.error, this.parkedChildDevice = false, this.invite, this.removedFrom, this.quickEmail});
  /// Signed out, but this phone remembers the parent for biometric sign-in (their email).
  final String? quickEmail;
  final AppMode mode;
  /// An email invitation waiting for this parent's answer (family_name, inviter_name, email).
  final Map<String, dynamic>? invite;
  /// Set once when this parent was removed from a family: the family's name, for an explanation.
  final String? removedFrom;
  final String? childId;
  final List<Map<String, dynamic>> profiles;
  final String? error;
  /// True when a parent signed in on a paired child device (admin mode).
  final bool parkedChildDevice;
}

final sessionProvider = StateNotifierProvider<SessionController, SessionState>((ref) => SessionController());

class SessionController extends StateNotifier<SessionState> {
  SessionController() : super(const SessionState(AppMode.loading));

  Api get api => Api.instance;
  GoTrueClient get auth => Supabase.instance.client.auth;

  /// Set after a parent types their password, so the app can offer biometric unlock once.
  bool justSignedIn = false;
  String? get userId => auth.currentUser?.id;

  Future<void> bootstrap() async {
    if (!AppConfig.isConfigured) {
      state = const SessionState(AppMode.unconfigured);
      return;
    }
    final user = auth.currentUser;
    final parked = await ParkedChildSession.read() != null;
    if (user == null) {
      await QuickSignIn.clear();
      state = const SessionState(AppMode.signedOut);
      return;
    }
    if (!user.isAnonymous) {
      final q = await QuickSignIn.read();
      if (q != null && q.id == user.id) {
        state = SessionState(AppMode.signedOut, quickEmail: q.email);
        return;
      }
      if (q != null) await QuickSignIn.clear();
    }
    try {
      if (user.isAnonymous) {
        await _routeChildDevice();
      } else {
        try {
          await api.parentDashboard();
          state = SessionState(AppMode.parent, parkedChildDevice: parked);
        } on AppException catch (e) {
          if (e.code == 'FORBIDDEN') {
            // Not in a family: explain a removal first, then offer a waiting invitation, else start setup.
            final removed = await _optional<String>('take_removal_notice');
            final invite = await _optional<Map>('get_my_email_invite');
            state = invite != null
                ? SessionState(AppMode.inviteOffer, invite: Map<String, dynamic>.from(invite), removedFrom: removed)
                : SessionState(AppMode.parentSetup, parkedChildDevice: parked, removedFrom: removed);
          } else if (e.isNetwork) {
            state = SessionState(AppMode.parent, parkedChildDevice: parked, error: e.message);
          } else {
            rethrow;
          }
        }
      }
    } on AppException catch (e) {
      if (e.code == 'session_expired') {
        await auth.signOut();
        state = const SessionState(AppMode.signedOut);
      } else {
        state = SessionState(AppMode.signedOut, error: e.message);
      }
    }
  }

  Future<T?> _optional<T>(String fn) async {
    try {
      final r = await api.rpc(fn);
      return r is T ? r : null;
    } catch (_) {
      return null;
    }
  }

  /// The invited parent answers the invitation shown by [AppMode.inviteOffer].
  Future<void> answerInvite(bool accept) async {
    await api.rpc(accept ? 'accept_my_email_invite' : 'decline_my_email_invite');
    await bootstrap();
  }

  /// Hides the "you were removed from …" explanation once read.
  void clearRemovalNotice() {
    state = SessionState(state.mode, childId: state.childId, profiles: state.profiles, error: state.error,
        parkedChildDevice: state.parkedChildDevice, invite: state.invite);
  }

  /// True for a parent who joined from an email invitation and has not chosen a password yet.
  bool get needsInvitePassword {
    final m = auth.currentUser?.userMetadata;
    return m?['njoomi_invited'] == true && m?['njoomi_password_set'] != true;
  }

  Future<void> _routeChildDevice() async {
    List<Map<String, dynamic>> profiles;
    try {
      profiles = await api.deviceProfiles();
      await OfflineCache.put('device_profiles', profiles);
    } on AppException catch (e) {
      if (!e.isNetwork) rethrow;
      final c = await OfflineCache.get('device_profiles');
      profiles = c == null ? [] : List<Map<String, dynamic>>.from((c.value as List).map((x) => Map<String, dynamic>.from(x as Map)));
      if (profiles.isEmpty) rethrow;
    }
    if (profiles.isEmpty) {
      state = const SessionState(AppMode.childPairing);   // never paired, or revoked
    } else if (profiles.length == 1 && profiles.first['has_pin'] != true) {
      state = SessionState(AppMode.child, childId: profiles.first['id'] as String, profiles: profiles);
    } else {
      state = SessionState(AppMode.childPicker, profiles: profiles);
    }
  }

  // ---------------------------------------------------------------- parent auth
  Future<void> signIn(String email, String password) async {
    await _leaveQuick(keepFor: email);
    try {
      await auth.signInWithPassword(email: email.trim(), password: password);
    } catch (e) {
      throw mapError(e);
    }
    await OfflineCache.clearAll();   // never show another account's cached data
    justSignedIn = true;
    await bootstrap();
  }

  /// "Continue with Google". Returns false when the parent closed Google's window.
  /// A new Google user lands in the family setup like any new parent.
  Future<bool> signInWithGoogle() async {
    await _leaveQuick();
    try {
      if (!await GoogleAuth.signIn()) return false;
    } catch (e) {
      throw mapError(e);
    }
    if (kIsWeb) return true;   // the page goes to Google and comes back signed in
    await OfflineCache.clearAll();
    justSignedIn = true;
    await bootstrap();
    return true;
  }

  /// Returns true when the account needs email confirmation first.
  Future<bool> register(String email, String password) async {
    await _leaveQuick();
    try {
      final r = await auth.signUp(email: email.trim(), password: password, emailRedirectTo: AppConfig.authRedirect);
      if (r.session == null) return true;
    } catch (e) {
      throw mapError(e);
    }
    await bootstrap();
    return false;
  }

  Future<void> resetPassword(String email) async {
    try {
      await auth.resetPasswordForEmail(email.trim(), redirectTo: AppConfig.authRedirect);
    } catch (e) {
      throw mapError(e);
    }
  }

  /// Signs the parent out of this phone. With biometric sign-in turned on, the account is
  /// remembered so the sign-in screen can offer the fingerprint/face button; [forget] signs out completely.
  Future<void> signOut({bool forget = false}) async {
    final u = auth.currentUser;
    if (!forget && !kIsWeb && u != null && !u.isAnonymous && (u.email ?? '').isNotEmpty &&
        !state.parkedChildDevice && await Biometric.enabled(u.id) && await Biometric.available()) {
      await QuickSignIn.remember(u.id, u.email!);
      await OfflineCache.clearAll();
      await Reminders.cancelAll();
      state = SessionState(AppMode.signedOut, quickEmail: u.email);
      return;
    }
    await QuickSignIn.clear();
    try {
      await auth.signOut();
    } catch (_) {}
    await GoogleAuth.forget();
    await OfflineCache.clearAll();
    await ParkedChildSession.clear();
    await Reminders.cancelAll();
    state = const SessionState(AppMode.signedOut);
  }

  // ---------------------------------------------------------------- child device
  /// Biometric sign-in from the sign-in screen for the remembered parent.
  Future<bool> quickSignIn() async {
    final q = await QuickSignIn.read();
    if (q == null || auth.currentUser?.id != q.id) {
      await QuickSignIn.clear();
      state = const SessionState(AppMode.signedOut);
      return false;
    }
    if (!await Biometric.authenticate(tr('سجّل الدخول إلى نجومي', 'Sign in to NJOOMI'))) return false;
    await QuickSignIn.clear();
    await bootstrap();
    return true;
  }

  /// "Use another account": forget the remembered parent on this phone.
  Future<void> forgetQuick() => signOut(forget: true);

  /// Before another sign-in on this phone, end a remembered parent session
  /// (kept when [keepFor] is the same parent signing in with their password).
  Future<void> _leaveQuick({String? keepFor}) async {
    final q = await QuickSignIn.read();
    if (q == null) return;
    await QuickSignIn.clear();
    final same = keepFor != null && keepFor.trim().toLowerCase() == q.email.toLowerCase();
    if (!same && auth.currentUser?.id == q.id) {
      try {
        await auth.signOut();
      } catch (_) {}
    }
  }

  Future<void> pairDevice(String code) async {
    await _leaveQuick();
    final fresh = auth.currentUser == null;
    try {
      if (fresh) await auth.signInAnonymously();
    } catch (e) {
      throw mapError(e);
    }
    final clean = code.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    try {
      final r = await api.rpc('redeem_pairing_code', {'p_code': clean, 'p_label': kIsWeb ? tr('آيباد / متصفح', 'iPad / browser') : 'Android'});
      if (r is Map && r['error'] != null) throw AppException(r['error'] as String);
    } catch (e) {
      // A device that could not pair keeps no temporary login behind (UAT NJM-009).
      if (fresh) {
        try {
          await api.rpc('discard_unpaired_device');
        } catch (_) {}
        try {
          await auth.signOut(scope: SignOutScope.local);
        } catch (_) {}
      }
      throw mapError(e);
    }
    await _routeChildDevice();
  }

  Future<bool> selectChild(String childId, {String? pin}) async {
    final p = state.profiles.firstWhere((x) => x['id'] == childId);
    if (p['has_pin'] == true && p['unlocked'] != true) {
      final ok = await api.rpc<bool>('unlock_child', {'p_child': childId, 'p_pin': pin ?? ''});
      if (!ok) return false;
    }
    state = SessionState(AppMode.child, childId: childId, profiles: state.profiles);
    return true;
  }

  Future<void> leaveChild() async {
    final id = state.childId;
    if (id != null && state.profiles.length > 1) {
      try {
        await api.rpc('lock_child', {'p_child': id});
      } catch (_) {}
    }
    await _routeChildDevice();
  }

  /// A parent wants admin mode on a shared/child device: park the device session
  /// and sign in with the parent account. Required by the spec before admin access.
  Future<void> parentSignInOnChildDevice(String email, String password) async {
    final refresh = auth.currentSession?.refreshToken;
    if (refresh != null) await ParkedChildSession.park(refresh);
    try {
      await auth.signInWithPassword(email: email.trim(), password: password);
    } catch (e) {
      await _restoreParked();
      throw mapError(e);
    }
    await bootstrap();
  }

  Future<void> exitParentMode() async {
    try {
      await auth.signOut();
    } catch (_) {}
    await _restoreParked();
  }

  Future<void> _restoreParked() async {
    final t = await ParkedChildSession.read();
    await ParkedChildSession.clear();
    if (t != null) {
      try {
        await auth.setSession(t);
      } catch (_) {}
    }
    await bootstrap();
  }
}

// ---------------------------------------------------------------- preferences
class UiPrefs {
  const UiPrefs({this.themeMode = ThemeMode.system, this.reduceMotion = false});
  final ThemeMode themeMode;
  final bool reduceMotion;
}

final uiPrefsProvider = StateNotifierProvider<UiPrefsController, UiPrefs>((ref) => UiPrefsController()..load());

class UiPrefsController extends StateNotifier<UiPrefs> {
  UiPrefsController() : super(const UiPrefs());

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    state = UiPrefs(
      themeMode: ThemeMode.values[p.getInt('theme_mode') ?? 0],
      reduceMotion: p.getBool('reduce_motion') ?? false,
    );
  }

  Future<void> setTheme(ThemeMode m) async {
    state = UiPrefs(themeMode: m, reduceMotion: state.reduceMotion);
    (await SharedPreferences.getInstance()).setInt('theme_mode', m.index);
  }

  Future<void> setReduceMotion(bool v) async {
    state = UiPrefs(themeMode: state.themeMode, reduceMotion: v);
    (await SharedPreferences.getInstance()).setBool('reduce_motion', v);
  }
}

bool reduceMotionOf(BuildContext context, WidgetRef ref) =>
    ref.read(uiPrefsProvider).reduceMotion || MediaQuery.of(context).disableAnimations;
