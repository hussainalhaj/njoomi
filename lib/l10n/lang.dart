import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's language: Arabic (right-to-left) or English (left-to-right) — UAT NJM-012.
/// The first launch follows the phone's language; the choice is remembered afterwards.
class Lang {
  Lang._();
  static String code = 'ar';
  static bool get en => code == 'en';
  static TextDirection get direction => en ? TextDirection.ltr : TextDirection.rtl;
  static Locale get locale => Locale(code);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      code = p.getString('lang') ?? (PlatformDispatcher.instance.locale.languageCode == 'ar' ? 'ar' : 'en');
    } catch (_) {
      code = 'ar';
    }
  }

  static Future<void> save(String c) async {
    code = c;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('lang', c);
    } catch (_) {}
  }
}

/// Picks the text for the current language.
String tr(String ar, String en) => Lang.en ? en : ar;

/// Rebuilds the whole app when the language changes.
final langProvider = StateProvider<String>((ref) => Lang.code);

/// Switches the language for the whole app.
Future<void> setLanguage(WidgetRef ref, String code) async {
  await Lang.save(code);
  ref.read(langProvider.notifier).state = code;
}
