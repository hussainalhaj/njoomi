import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/live.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/reminders.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'parent_activities.dart';
import 'parent_approvals.dart';
import 'parent_children.dart';
import 'parent_reports.dart';
import 'parent_rewards.dart';
import 'parent_settings.dart';
import 'getting_started.dart';
import 'premium_screen.dart';
import '../../core/plan.dart';
import '../../l10n/lang.dart';

/// Family-wide data used by several parent screens.
class FamilyData extends ChangeNotifier {
  final api = Api.instance;
  Map<String, dynamic>? dash;
  Object? error;
  bool loading = true;

  List<Map<String, dynamic>> get children =>
      List<Map<String, dynamic>>.from(((dash?['children'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
  String get familyId => (dash?['family']?['id'] ?? '') as String;
  String get familyName => (dash?['family']?['name'] ?? '') as String;
  bool get isOwner => dash?['role'] == 'owner';
  String get today => (dash?['today'] ?? isoDate(DateTime.now())) as String;

  String childName(String? id) {
    final c = children.where((c) => c['id'] == id);
    return c.isEmpty ? '' : ((c.first['nickname'] ?? c.first['name']) as String);
  }

  Future<void> refresh() async {
    try {
      dash = await api.parentDashboard();
      error = null;
      LiveSync.instance.start(familyId);
    } catch (e) {
      error = e;
    }
    loading = false;
    notifyListeners();
  }
}

final familyProvider = ChangeNotifierProvider<FamilyData>((ref) => FamilyData()..refresh());

class ParentShell extends ConsumerStatefulWidget {
  const ParentShell({super.key});
  @override
  ConsumerState<ParentShell> createState() => _ParentShellState();
}

class _ParentShellState extends ConsumerState<ParentShell> {
  int tab = 0;
  Timer? timer;
  StreamSubscription<void>? _live;
  StreamSubscription<Map<String, dynamic>>? _notes;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => ref.read(familyProvider).refresh());
    // Live updates from the children's devices and the other parent.
    _live = LiveSync.instance.changes.listen((_) => ref.read(familyProvider).refresh());
    _notes = LiveSync.instance.notifications.listen((n) {
      final uid = ref.read(sessionProvider.notifier).userId;
      if (!mounted || n['recipient_user_id'] == null || n['recipient_user_id'] != uid) return;
      LiveSync.present(n, (msg) => toast(context, msg));
    });
    Reminders.syncParent();
    onPremiumRequired = () {
      ref.read(planProvider).refresh();
      if (mounted) openPremiumFromError(context);
    };
    Billing.instance.start();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await GettingStarted.isPending() && mounted) GettingStarted.open(context);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    _live?.cancel();
    _notes?.cancel();
    super.dispose();
  }

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    final session = ref.watch(sessionProvider);
    final pendingCount = asInt(fam.dash?['pending_submissions']) + asInt(fam.dash?['pending_redemptions']);
    final titles = [Ar.navDashboard, Ar.navChildren, Ar.navActivities, Ar.navApprovals, Ar.navParentRewards];
    final pages = [
      Dashboard(onTab: (i) => setState(() => tab = i)),
      const ChildrenScreen(),
      const ActivitiesScreen(),
      const ApprovalsScreen(),
      const RewardsAdminScreen(),
    ];
    final drawerItems = [
      (Icons.dashboard_outlined, Ar.navDashboard), (Icons.groups_outlined, Ar.navChildren),
      (Icons.checklist, Ar.navActivities), (Icons.fact_check_outlined, Ar.navApprovals),
      (Icons.card_giftcard, Ar.navParentRewards), (Icons.bar_chart, Ar.navReports), (Icons.settings_outlined, Ar.navSettings),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tab == 0 ? fam.familyName : titles[tab]),
        actions: [
          IconButton(
            tooltip: Ar.notificationsTitle,
            onPressed: () => _open(const ParentNotifications()),
            icon: Badge(isLabelVisible: asInt(fam.dash?['unread']) > 0, label: Text('${fam.dash?['unread'] ?? ''}'),
                child: const Icon(Icons.notifications_outlined)),
          ),
        ],
      ),
      drawer: NavigationDrawer(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          Navigator.pop(context);
          if (i < 5) {
            setState(() => tab = i);
          } else if (i == 5) {
            _open(const ReportsScreen());
          } else {
            _open(const SettingsScreen());
          }
        },
        children: [
          const Padding(padding: EdgeInsets.all(20), child: BrandMark(size: 56)),
          for (final item in drawerItems)
            NavigationDrawerDestination(icon: Icon(item.$1), label: Text(item.$2)),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.workspace_premium, color: Brand.goldDeep),
            title: Text(tr('نجومي بريميوم', 'NJOOMI Premium')),
            subtitle: Text(planLabel(ref.watch(planProvider))),
            onTap: () {
              Navigator.pop(context);
              showPremium(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: Text(tr('دليل البداية', 'Getting started guide')),
            onTap: () {
              Navigator.pop(context);
              GettingStarted.open(context);
            },
          ),
          const Divider(),
          if (session.parkedChildDevice)
            ListTile(
              leading: const Icon(Icons.child_care),
              title: Text(tr('الخروج من وضع ولي الأمر', 'Leave parent mode')),
              onTap: () => ref.read(sessionProvider.notifier).exitParentMode(),
            )
          else
            ListTile(
              leading: const Icon(Icons.logout),
              title: Text(Ar.logout),
              onTap: () async {
                if (await confirmDialog(context, Ar.logout, tr('هل تريد تسجيل الخروج من هذا الجهاز؟', 'Do you want to sign out from this device?'))) {
                  ref.read(sessionProvider.notifier).signOut();
                }
              },
            ),
        ],
      ),
      body: Column(children: [
        if (session.parkedChildDevice)
          MaterialBanner(
            content: Text(tr('أنت في وضع ولي الأمر على جهاز طفل.', 'You are in parent mode on a child\'s device.')),
            actions: [TextButton(onPressed: () => ref.read(sessionProvider.notifier).exitParentMode(), child: Text(tr('خروج', 'Exit')))],
          ),
        Expanded(child: IndexedStack(index: tab, children: pages)),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Ar.navDashboard),
          NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups), label: Ar.navChildren),
          NavigationDestination(icon: Icon(Icons.checklist), label: Ar.navActivities),
          NavigationDestination(
            icon: Badge(isLabelVisible: pendingCount > 0, label: Text('$pendingCount'), child: const Icon(Icons.fact_check_outlined)),
            label: Ar.navApprovals,
          ),
          NavigationDestination(icon: Icon(Icons.card_giftcard_outlined), selectedIcon: Icon(Icons.card_giftcard), label: Ar.navParentRewards),
        ],
      ),
    );
  }
}

class Dashboard extends ConsumerWidget {
  const Dashboard({super.key, required this.onTab});
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fam = ref.watch(familyProvider);
    if (fam.loading) return const LoadingView();
    if (fam.dash == null) return ErrorView(fam.error ?? 'unknown', onRetry: fam.refresh);
    final d = fam.dash!;
    final kids = fam.children;
    return RefreshIndicator(
      onRefresh: fam.refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        const PlanBanner(),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            StatTile(label: Ar.pendingApprovals, value: '${d['pending_submissions']}', icon: Icons.fact_check, color: Brand.warning, onTap: () => onTab(3)),
            StatTile(label: Ar.pendingRewards, value: '${d['pending_redemptions']}', icon: Icons.redeem, color: Brand.goldDeep, onTap: () => onTab(3)),
            StatTile(label: Ar.pointsToday, value: fmtNum(d['points_today']), icon: Icons.star_rounded, color: Brand.goldDeep),
            StatTile(label: Ar.activeChildren, value: '${kids.length}', icon: Icons.groups, onTap: () => onTab(1)),
          ],
        ),
        if (asInt(d['awaiting_delivery']) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.local_shipping_outlined, color: Brand.goldDeep),
                title: Text('${Ar.awaitingDelivery}: ${d['awaiting_delivery']}'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => onTab(3),
              ),
            ),
          ),
        SectionTitle(Ar.navChildren, trailing: TextButton(onPressed: () => onTab(1), child: Text(tr('إدارة', 'Manage')))),
        if (kids.isEmpty) EmptyView(text: tr('أضف أطفالك من صفحة الأبناء', 'Add your children from the Children page')),
        for (final c in kids)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  ChildAvatar(photoPath: c['photo_path'] as String?, preset: c['avatar_preset'] as String?, color: c['color'] as String?),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((c['nickname'] ?? c['name']) as String, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      StarCount(asInt(c['available']), size: 15),
                      Text(tr('اليوم: ${c['approved_today']}/${c['scheduled_today']}  •  بانتظار: ${c['pending']}', 'Today: ${c['approved_today']}/${c['scheduled_today']}  •  Waiting: ${c['pending']}'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  IconButton.filledTonal(
                    tooltip: Ar.quickRecord,
                    icon: const Icon(Icons.playlist_add_check),
                    onPressed: () => quickRecord(context, ref, c),
                  ),
                  IconButton(
                    tooltip: Ar.viewProfile,
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChildDetailScreen(childId: c['id'] as String))),
                  ),
                ]),
              ),
            ),
          ),
        SectionTitle(Ar.recentActivity),
        for (final t in List<Map<String, dynamic>>.from(((d['recent'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map))))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(asInt(t['amount']) > 0 ? Icons.add_circle : Icons.remove_circle,
                color: asInt(t['amount']) > 0 ? Brand.success : Brand.danger),
            title: Text('${fam.childName(t['child_id'] as String?)} – ${t['description']}'),
            subtitle: Text(timeLabel(t['created_at'])),
            trailing: Text(fmtNum(t['amount']), textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
      ]),
    );
  }
}

/// Select a child, tick several activities done today, record them in one go.
Future<void> quickRecord(BuildContext context, WidgetRef ref, Map<String, dynamic> child) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => QuickRecordSheet(child: child),
  );
  if (changed == true) ref.read(familyProvider).refresh();
}

class QuickRecordSheet extends StatefulWidget {
  const QuickRecordSheet({super.key, required this.child});
  final Map<String, dynamic> child;
  @override
  State<QuickRecordSheet> createState() => _QuickRecordSheetState();
}

class _QuickRecordSheetState extends State<QuickRecordSheet> {
  final selected = <String>{};
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final cid = widget.child['id'] as String;
    return Loader<Map<String, dynamic>>(
      load: () => Api.instance.childDay(cid),
      builder: (context, day, reload) {
        final all = List<Map<String, dynamic>>.from(((day['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
        final acts = all
            .where((a) => a['day_status'] == null && a['kind'] != 'evaluated' && a['is_mosque_bonus'] != true &&
                asInt(a['approved']) + asInt(a['pending']) < asInt(a['max_per_period']))
            .toList();
        final pendingIds = [for (final a in all) ...List<String>.from((a['pending_ids'] ?? []) as List)];
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${Ar.quickRecord}: ${widget.child['nickname'] ?? widget.child['name']}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            if (pendingIds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.done_all),
                  label: Text(tr('الموافقة على ${pendingIds.length} طلب معلق', 'Approve ${pendingIds.length} pending requests')),
                  onPressed: busy ? null : () async {
                    setState(() => busy = true);
                    await guard(context, () => Api.instance.rpc('approve_submissions', {'p_ids': pendingIds}), success: tr('تمت الموافقة', 'Approved'));
                    if (context.mounted) Navigator.pop(context, true);
                  },
                ),
              ),
            const SizedBox(height: 8),
            Flexible(
              child: acts.isEmpty
                  ? EmptyView(text: tr('لا توجد أنشطة متبقية اليوم', 'No activities left today'))
                  : ListView(shrinkWrap: true, children: [
                      for (final a in acts)
                        CheckboxListTile(
                          value: selected.contains(a['id']),
                          onChanged: (v) => setState(() => v! ? selected.add(a['id'] as String) : selected.remove(a['id'])),
                          secondary: Icon(iconFor(a['icon'] as String?)),
                          title: Text(a['name'] as String),
                          subtitle: Text(fmtStars(a['points'])),
                        ),
                    ]),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: selected.isEmpty || busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      var n = 0;
                      for (final id in selected) {
                        final r = await guard(context, () => Api.instance.rpc('record_activity', {
                              'p_child': cid, 'p_activity': id, 'p_idem': newIdempotencyKey(), 'p_local_date': null, 'p_details': {},
                            }));
                        if (r != null) n++;
                      }
                      if (context.mounted) {
                        toast(context, tr('تم تسجيل $n نشاط', '$n activities recorded'));
                        Navigator.pop(context, true);
                      }
                    },
              child: Text(tr('تسجيل ${selected.length} نشاط', 'Record ${selected.length} activities')),
            ),
          ]),
        );
      },
    );
  }
}

class ParentNotifications extends ConsumerWidget {
  const ParentNotifications({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(Ar.notificationsTitle)),
        body: Loader<List<Map<String, dynamic>>>(
          load: () async {
            final uid = Api.instance.client.auth.currentUser!.id;
            final rows = await Api.instance.select('notifications', eq: {'recipient_user_id': uid}, order: 'created_at', limit: 100);
            try {
              await Api.instance.rpc('mark_notifications_read', {'p_ids': null, 'p_child': null});
              ref.read(familyProvider).refresh();
            } catch (_) {}
            return rows;
          },
          builder: (context, rows, reload) => rows.isEmpty
              ? const EmptyView(icon: Icons.notifications_none)
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (c, i) => Card(
                    child: ListTile(
                      leading: Icon(rows[i]['kind'] == 'redemption' ? Icons.redeem : Icons.fact_check, color: Theme.of(context).colorScheme.primary),
                      title: Text(rows[i]['body'] as String, style: TextStyle(
                          fontWeight: rows[i]['read_at'] == null ? FontWeight.w800 : FontWeight.w500)),
                      subtitle: Text(timeLabel(rows[i]['created_at'])),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ApprovalsScreen(standalone: true))),
                    ),
                  ),
                ),
        ),
      );
}
