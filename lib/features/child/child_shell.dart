import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/live.dart';
import '../../core/offline.dart';
import '../../core/reminders.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'child_home.dart';
import 'child_rewards.dart';
import 'child_tasks.dart';
import 'child_account.dart';

/// Shared state for one child session: summary + today's activities, with
/// offline fallback and the offline submission queue.
class ChildData extends ChangeNotifier {
  ChildData(this.childId);
  final String childId;
  final api = Api.instance;

  Map<String, dynamic>? summary;
  Map<String, dynamic>? day;
  List<QueuedSubmission> queued = [];
  bool live = true;
  DateTime? cachedAt;
  Object? error;
  bool loading = true;

  String get uiMode => (summary?['child']?['ui_mode'] ?? 'standard') as String;
  String get today => (day?['today'] ?? summary?['today'] ?? '') as String;

  Future<void> refresh({bool sync = true}) async {
    if (sync) {
      try {
        await OfflineQueue.sync(api);
      } catch (_) {}
    }
    try {
      final s = await liveOrCached<Map<String, dynamic>>('summary:$childId', () => api.childSummary(childId));
      final d = await liveOrCached<Map<String, dynamic>>('day:$childId', () => api.childDay(childId));
      summary = Map<String, dynamic>.from(s.value);
      day = Map<String, dynamic>.from(d.value);
      live = s.live && d.live;
      cachedAt = s.cachedAt;
      error = null;
      LiveSync.instance.start((summary?['child']?['family_id'] ?? '') as String);
    } catch (e) {
      error = e;
    }
    queued = (await OfflineQueue.all()).where((q) => q.childId == childId).toList();
    loading = false;
    notifyListeners();
  }
}

final childDataProvider = ChangeNotifierProvider.family<ChildData, String>((ref, id) => ChildData(id)..refresh());

class ChildShell extends ConsumerStatefulWidget {
  const ChildShell({super.key, required this.childId});
  final String childId;
  @override
  ConsumerState<ChildShell> createState() => _ChildShellState();
}

class _ChildShellState extends ConsumerState<ChildShell> with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _timer;
  StreamSubscription<void>? _live;
  StreamSubscription<Map<String, dynamic>>? _notes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _tick());
    // Live updates: new activities, approvals and stars from the parent appear right away.
    _live = LiveSync.instance.changes.listen((_) => ref.read(childDataProvider(widget.childId)).refresh(sync: false));
    _notes = LiveSync.instance.notifications.listen((n) {
      if (!mounted || n['recipient_child_id'] != widget.childId) return;
      LiveSync.present(n, (msg) => toast(context, msg));
    });
    Reminders.syncChild();
    Future.microtask(() => Api.instance.rpc('device_heartbeat').catchError((_) => null));
  }

  Future<void> _tick() async {
    final d = ref.read(childDataProvider(widget.childId));
    await d.refresh();
    if (d.error is AppException && (d.error as AppException).code == 'FORBIDDEN') {
      // Device access was revoked or the profile was locked: go back to routing.
      ref.read(sessionProvider.notifier).bootstrap();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // LiveSync also refreshes on resume; _tick additionally syncs the offline queue and checks access.
    if (state == AppLifecycleState.resumed) _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _live?.cancel();
    _notes?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(childDataProvider(widget.childId));
    final color = Brand.parse(data.summary?['child']?['color'] as String?);
    final pages = [
      ChildHome(data: data, onGoTasks: () => setState(() => _tab = 1), onGoRewards: () => setState(() => _tab = 2)),
      ChildTasks(data: data),
      ChildRewards(data: data),
      ChildAchievements(data: data),
      ChildAccount(data: data),
    ];
    return Theme(
      data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(primary: color),
          navigationBarTheme: Theme.of(context).navigationBarTheme),
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            if (!data.live) OfflineBanner(at: data.cachedAt),
            Expanded(child: IndexedStack(index: _tab, children: pages)),
          ]),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          labelBehavior: data.uiMode == 'early'
              ? NavigationDestinationLabelBehavior.onlyShowSelected
              : NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: Ar.navHome),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: data.queued.isNotEmpty,
                label: Text('${data.queued.length}'),
                child: const Icon(Icons.task_alt_outlined),
              ),
              selectedIcon: const Icon(Icons.task_alt),
              label: Ar.navTasks,
            ),
            NavigationDestination(icon: Icon(Icons.card_giftcard_outlined), selectedIcon: Icon(Icons.card_giftcard), label: Ar.navRewards),
            NavigationDestination(icon: Icon(Icons.emoji_events_outlined), selectedIcon: Icon(Icons.emoji_events), label: Ar.navAchievements),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: (data.summary?['unread'] ?? 0) != 0,
                child: const Icon(Icons.person_outline),
              ),
              selectedIcon: const Icon(Icons.person),
              label: Ar.navAccount,
            ),
          ],
        ),
      ),
    );
  }
}
