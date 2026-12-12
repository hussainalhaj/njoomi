import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'reminders.dart';

/// Live updates (Supabase Realtime). One channel per family streams changes to the tables the
/// parent and child screens show, so a change made on one device appears on the others without
/// pulling to refresh. Row-level security still applies: each device only receives rows it can read.
///
///  * [changes] fires (debounced) whenever family data changed, or the app came back to the foreground.
///  * [notifications] fires with each new notification row addressed to this user / child device.
class LiveSync with WidgetsBindingObserver {
  LiveSync._();
  static final instance = LiveSync._();

  static const _tables = [
    'activities', 'activity_assignments', 'activity_submissions', 'points_accounts', 'points_transactions',
    'rewards', 'reward_assignments', 'reward_redemptions', 'children', 'child_goals',
  ];

  final _changes = StreamController<void>.broadcast();
  final _notes = StreamController<Map<String, dynamic>>.broadcast();
  Stream<void> get changes => _changes.stream;
  Stream<Map<String, dynamic>> get notifications => _notes.stream;

  RealtimeChannel? _channel;
  String? _familyId;
  Timer? _debounce;
  bool _observing = false;
  int _gen = 0;
  StreamSubscription<AuthState>? _auth;
  bool foreground = true;

  /// Starts (or keeps) the live channel for [familyId]. Safe to call on every build.
  void start(String familyId) {
    if (familyId.isEmpty) return;
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
      // Sign-out stops the stream; a new sign-in (e.g. parent mode on a child device) reconnects
      // with the new account, so each account only ever receives what it is allowed to read.
      _auth = Supabase.instance.client.auth.onAuthStateChange.listen((s) {
        if (s.event == AuthChangeEvent.signedOut) {
          stop();
        } else if (s.event == AuthChangeEvent.signedIn && _familyId != null) {
          _subscribe();
        }
      });
    }
    if (_familyId == familyId && _channel != null) return;
    _familyId = familyId;
    _subscribe();
  }

  void _subscribe() {
    final fid = _familyId;
    if (fid == null) return;
    final client = Supabase.instance.client;
    final old = _channel;
    _channel = null;
    if (old != null) client.removeChannel(old);
    final filter = PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'family_id', value: fid);
    var ch = client.channel('family-live-$fid-${_gen++}');
    for (final t in _tables) {
      ch = ch.onPostgresChanges(
          event: PostgresChangeEvent.all, schema: 'public', table: t, filter: filter, callback: (_) => _changed());
    }
    ch = ch.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'notifications',
      filter: filter,
      callback: (p) {
        _notes.add(Map<String, dynamic>.from(p.newRecord));
        _changed();
      },
    );
    _channel = ch..subscribe();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => _changes.add(null));
  }

  /// Stops listening (sign-out, leaving parent mode, unlinking a device).
  void stop() {
    _debounce?.cancel();
    final old = _channel;
    _channel = null;
    _familyId = null;
    if (old != null) Supabase.instance.client.removeChannel(old);
  }

  /// Releases everything (tests / app shutdown).
  void dispose() {
    stop();
    _auth?.cancel();
    _auth = null;
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _observing = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground && _familyId != null) {
      // The socket may have dropped while in the background: reconnect, then refresh once.
      _subscribe();
      _changes.add(null);
    }
  }

  /// Shows a new notification: a banner inside the app when it is open, or a phone notification
  /// when it is in the background (Android and iPhone apps; the web app only shows the banner).
  static void present(Map<String, dynamic> n, void Function(String) banner) {
    final title = (n['title'] ?? '') as String;
    final body = (n['body'] ?? '') as String;
    if (title.isEmpty && body.isEmpty) return;
    if (instance.foreground) {
      banner(body.isEmpty ? title : (title.isEmpty ? body : '$title: $body'));
    } else {
      Reminders.showNow(title.isEmpty ? 'نجومي' : title, body);
    }
  }
}
