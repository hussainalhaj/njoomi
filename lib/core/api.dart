import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../l10n/ar.dart';
import '../l10n/lang.dart';

const _uuid = Uuid();
String newIdempotencyKey() => _uuid.v4();

/// A failure with a stable code and an Arabic message for the UI.
class AppException implements Exception {
  AppException(this.code, [String? message]) : message = message ?? Ar.errors[code] ?? Ar.errors['unknown']!;
  final String code;
  final String message;
  bool get isNetwork => code == 'network';
  @override
  String toString() => message;
}

/// Set by the parent app: opens the Premium screen when the server answers PREMIUM_REQUIRED (a Free-plan limit).
void Function()? onPremiumRequired;

AppException mapError(Object e) {
  if (e is AppException) return e;
  if (e is SocketException || e is TimeoutException || e is HttpException) return AppException('network');
  if (e is PostgrestException) {
    final msg = e.message;
    if (msg.contains('PREMIUM_REQUIRED')) {
      onPremiumRequired?.call();
      return AppException('PREMIUM_REQUIRED', tr('هذه الميزة ضمن نجومي بريميوم.', 'This feature is part of NJOOMI Premium.'));
    }
    for (final code in Ar.errors.keys) {
      if (msg.contains(code)) return AppException(code);
    }
    if (e.code == '42501') return AppException('FORBIDDEN');
    if (e.code == 'PGRST301' || msg.contains('JWT')) return AppException('session_expired');
    return AppException('unknown');
  }
  if (e is AuthException) {
    final c = e.code ?? '';
    if (c.contains('invalid_credentials') || e.message.contains('Invalid login')) return AppException('invalid_credentials');
    if (c.contains('email_not_confirmed')) return AppException('email_not_confirmed');
    if (c.contains('user_already_exists') || c.contains('email_exists')) return AppException('user_already_exists');
    if (c.contains('weak_password')) return AppException('weak_password');
    if (e.statusCode == '0' || e.message.contains('SocketException')) return AppException('network');
    return AppException('unknown', e.message);
  }
  final s = e.toString();
  if (s.contains('SocketException') || s.contains('ClientException') || s.contains('Failed host lookup')) {
    return AppException('network');
  }
  return AppException('unknown');
}

/// Thin wrapper over the Supabase client. All writes are server RPCs.
class Api {
  Api(this.client);
  final SupabaseClient client;

  static Api get instance => Api(Supabase.instance.client);

  Future<T> rpc<T>(String fn, [Map<String, dynamic>? params]) async {
    try {
      final r = await client.rpc(fn, params: params).timeout(const Duration(seconds: 20));
      return r as T;
    } catch (e) {
      throw mapError(e);
    }
  }

  Future<List<Map<String, dynamic>>> select(String table,
      {String columns = '*',
      Map<String, Object>? eq,
      String? order,
      bool ascending = false,
      int? limit,
      String? inColumn,
      List<Object>? inValues}) async {
    try {
      var q = client.from(table).select(columns);
      eq?.forEach((k, v) => q = q.eq(k, v));
      if (inColumn != null && inValues != null) q = q.inFilter(inColumn, inValues);
      final PostgrestTransformBuilder<List<Map<String, dynamic>>> t =
          order == null ? q : q.order(order, ascending: ascending);
      final res = await (limit == null ? t : t.limit(limit)).timeout(const Duration(seconds: 20));
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      throw mapError(e);
    }
  }

  // ---- convenience wrappers used across screens
  Future<Map<String, dynamic>> childSummary(String childId) async =>
      Map<String, dynamic>.from(await rpc('get_child_summary', {'p_child': childId}));

  Future<Map<String, dynamic>> childDay(String childId, {String? date}) async =>
      Map<String, dynamic>.from(await rpc('get_child_day', {'p_child': childId, 'p_date': date}));

  Future<Map<String, dynamic>> parentDashboard() async => Map<String, dynamic>.from(await rpc('get_parent_dashboard'));

  Future<List<Map<String, dynamic>>> deviceProfiles() async =>
      List<Map<String, dynamic>>.from(await rpc('get_device_profiles') as List);
}
