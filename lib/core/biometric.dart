import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fingerprint / face unlock for parent accounts. The account stays signed in on the phone
/// (tokens in encrypted storage); when enabled, the app asks for the phone's biometric check
/// every time it is opened or brought back after a short while.
class Biometric {
  static final _auth = LocalAuthentication();

  static Future<bool> available() async {
    if (kIsWeb) return false;   // browsers (the iPad web app) have no biometric API here
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Shows the phone's own biometric sheet. The phone PIN/pattern is accepted as a fallback, like banking apps.
  static Future<bool> authenticate(String reason) async {
    if (kIsWeb) return false;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: false),
      );
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> enabled(String userId) async =>
      (await SharedPreferences.getInstance()).getBool('bio_on_$userId') ?? false;

  static Future<void> setEnabled(String userId, bool on) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('bio_on_$userId', on);
    await p.setBool('bio_asked_$userId', true);
  }

  static Future<bool> asked(String userId) async =>
      (await SharedPreferences.getInstance()).getBool('bio_asked_$userId') ?? false;
}
