import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import '../l10n/lang.dart';

/// "Continue with Google" for parents.
///
/// Android uses the phone's Google account picker and hands Google's ID token to Supabase.
/// The web version (iPads) goes through Google's sign-in page and comes back to the app.
/// iPhone/iPad apps get this together with Sign in with Apple (App Store rule 4.8).
class GoogleAuth {
  /// The "NJOOMI web (Supabase)" OAuth client in Google Cloud project njoomi-play. Not a secret.
  static const webClientId = '706388241101-6ni2mpvvii2nivp90ciu7p00ahkd3uhl.apps.googleusercontent.com';

  static bool get supported => kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static bool _ready = false;

  /// Signs the parent in with Google. Returns false when they closed the Google window.
  /// On the web the page leaves for Google and comes back signed in.
  static Future<bool> signIn() async {
    final auth = Supabase.instance.client.auth;
    if (kIsWeb) {
      final back = Uri.base.replace(query: '', fragment: '').toString().replaceAll(RegExp(r'[?#]+$'), '');
      await auth.signInWithOAuth(OAuthProvider.google, redirectTo: back);
      return true;
    }
    final google = GoogleSignIn.instance;
    if (!_ready) {
      await google.initialize(serverClientId: webClientId);
      _ready = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await google.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return false;
      throw AppException('google_failed');
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) throw AppException('google_failed');
    await auth.signInWithIdToken(provider: OAuthProvider.google, idToken: idToken);
    return true;
  }

  /// So the next "Continue with Google" shows the account picker again.
  static Future<void> forget() async {
    if (kIsWeb || !_ready) return;
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }
}

/// White "Continue with Google" button with Google's four-colour G.
class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onPressed, this.busy = false});
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        key: const Key('google-signin'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1F1F1F),
          side: const BorderSide(color: Color(0xFF747775)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        ),
        onPressed: busy ? null : onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          busy
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              : const SizedBox(height: 20, width: 20, child: CustomPaint(painter: _GoogleG())),
          const SizedBox(width: 12),
          Text(tr('المتابعة باستخدام Google', 'Continue with Google'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _GoogleG extends CustomPainter {
  const _GoogleG();
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    Paint p(int c) => Paint()
      ..color = Color(c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.14159265 / 180;
    canvas.drawArc(rect, -40 * deg, -100 * deg, false, p(0xFFEA4335)); // red, top
    canvas.drawArc(rect, -140 * deg, -90 * deg, false, p(0xFFFBBC05)); // yellow, left
    canvas.drawArc(rect, -230 * deg, -95 * deg, false, p(0xFF34A853)); // green, bottom
    canvas.drawArc(rect, 35 * deg, -35 * deg, false, p(0xFF4285F4)); // blue, right
    canvas.drawRect(Rect.fromLTWH(s * 0.5, s * 0.42, s * 0.5, stroke * 0.9), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
