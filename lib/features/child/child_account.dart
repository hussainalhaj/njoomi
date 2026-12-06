import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import '../auth/auth_screens.dart';
import 'child_rewards.dart';
import 'child_shell.dart';
import '../../l10n/lang.dart';

class ChildAccount extends ConsumerWidget {
  const ChildAccount({super.key, required this.data});
  final ChildData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = data.summary;
    if (s == null) return const LoadingView();
    final c = Map<String, dynamic>.from(s['child'] as Map);
    final profiles = ref.watch(sessionProvider).profiles;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Align(alignment: AlignmentDirectional.centerEnd, child: LanguageButton()),
      Center(child: ChildAvatar(photoPath: c['photo_path'] as String?, preset: c['avatar_preset'] as String?,
          color: c['color'] as String?, size: 96)),
      const SizedBox(height: 10),
      Center(child: Text((c['nickname'] ?? c['name']) as String, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: StatTile(label: Ar.yourStars, value: fmtNum(s['available']), icon: Icons.star_rounded, color: Brand.goldDeep)),
        const SizedBox(width: 10),
        Expanded(child: StatTile(label: Ar.lifetimeStars, value: fmtNum(s['lifetime_earned']), icon: Icons.auto_graph)),
      ]),
      const SizedBox(height: 12),
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.receipt_long),
            title: Text(Ar.pointsHistory),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PointsHistory(childId: data.childId))),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.card_giftcard),
            title: Text(Ar.myRedemptions),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RedemptionHistory(data: data))),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Badge(isLabelVisible: asInt(s['unread']) > 0, child: const Icon(Icons.notifications_outlined)),
            title: Text(Ar.notificationsTitle),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChildNotifications(data: data))),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            const Icon(Icons.format_quote_rounded, color: Brand.goldDeep, size: 32),
            const SizedBox(width: 8),
            Expanded(child: Text(_motivation(asInt(s['approved_today'])), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          ]),
        ),
      ),
      const SizedBox(height: 20),
      if (profiles.length > 1)
        OutlinedButton.icon(
          icon: const Icon(Icons.switch_account),
          label: Text(tr('تبديل الحساب', 'Switch account')),
          onPressed: () => ref.read(sessionProvider.notifier).leaveChild(),
        ),
      const SizedBox(height: 10),
      TextButton.icon(
        icon: const Icon(Icons.admin_panel_settings_outlined),
        label: Text(Ar.parentMode),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen(onChildDevice: true))),
      ),
    ]);
  }

  String _motivation(int doneToday) {
    final msgs = [
      tr('كل خطوة صغيرة تقرّبك من هدفك. ابدأ بمهمة واحدة!', 'Every small step brings you closer to your goal. Start with one task!'),
      tr('أحسنت! استمر، أنت تبني عادات رائعة.', 'Well done! Keep going, you are building great habits.'),
      tr('ما شاء الله! يومك مليء بالإنجازات.', 'Amazing! Your day is full of achievements.'),
    ];
    return msgs[doneToday == 0 ? 0 : (doneToday < 3 ? 1 : 2)];
  }
}

class PointsHistory extends StatelessWidget {
  const PointsHistory({super.key, required this.childId});
  final String childId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(Ar.pointsHistory)),
        body: Loader<List<Map<String, dynamic>>>(
          load: () => Api.instance.select('points_transactions',
              columns: 'id,type,amount,description,created_at,local_date', eq: {'child_id': childId},
              order: 'created_at', limit: 200),
          builder: (context, rows, reload) => rows.isEmpty
              ? const EmptyView()
              : RefreshIndicator(
                  onRefresh: reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (c, i) => TxTile(tx: rows[i]),
                  ),
                ),
        ),
      );
}

class TxTile extends StatelessWidget {
  const TxTile({super.key, required this.tx, this.onTap, this.trailingExtra});
  final Map<String, dynamic> tx;
  final VoidCallback? onTap;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final amt = asInt(tx['amount']);
    final pos = amt > 0;
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: (pos ? Brand.success : Brand.danger).withValues(alpha: 0.12),
        child: Icon(pos ? Icons.add : Icons.remove, color: pos ? Brand.success : Brand.danger),
      ),
      title: Text(tx['description'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('${Ar.txTypes[tx['type']] ?? tx['type']} • ${timeLabel(tx['created_at'])}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${pos ? '+' : '−'}${fmtNum(amt.abs())}', textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pos ? Brand.success : Brand.danger)),
        if (trailingExtra != null) trailingExtra!,
      ]),
    );
  }
}

class ChildAchievements extends StatelessWidget {
  const ChildAchievements({super.key, required this.data});
  final ChildData data;

  @override
  Widget build(BuildContext context) {
    if (data.summary?['achievements_enabled'] == false) {
      return EmptyView(text: tr('الإنجازات غير مفعّلة حالياً.', 'Achievements are turned off for now.'), icon: Icons.emoji_events_outlined);
    }
    return Loader<(List<Map<String, dynamic>>, Set<String>)>(
      load: () async {
        final all = await Api.instance.select('achievements', eq: {'is_enabled': true}, order: 'threshold', ascending: true);
        final mine = await Api.instance.select('child_achievements', columns: 'achievement_id', eq: {'child_id': data.childId});
        return (all, mine.map((e) => e['achievement_id'] as String).toSet());
      },
      builder: (context, d, reload) {
        final (all, mine) = d;
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(Ar.navAchievements, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('${mine.length} من ${all.length}', '${mine.length} of ${all.length}')),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.95,
              children: [
                for (final a in all)
                  Builder(builder: (_) {
                    final got = mine.contains(a['id']);
                    return Card(
                      child: Semantics(
                        label: tr('${a['name']}: ${got ? 'تم الحصول عليه' : 'لم يتحقق بعد'}', '${a['name']}: ${got ? 'earned' : 'not yet'}'),
                        excludeSemantics: true,
                        child: Opacity(
                          opacity: got ? 1 : 0.45,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(iconFor(a['icon'] as String?), size: 48, color: got ? Brand.goldDeep : Colors.grey),
                              const SizedBox(height: 6),
                              Text(a['name'] as String, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                              Text(a['description'] as String, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                              if (got) const Icon(Icons.check_circle, color: Brand.success, size: 18),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ]),
        );
      },
    );
  }
}

class ChildNotifications extends StatelessWidget {
  const ChildNotifications({super.key, required this.data});
  final ChildData data;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(Ar.notificationsTitle)),
        body: Loader<List<Map<String, dynamic>>>(
          load: () async {
            final rows = await Api.instance.select('notifications',
                eq: {'recipient_child_id': data.childId}, order: 'created_at', limit: 100);
            try {
              await Api.instance.rpc('mark_notifications_read', {'p_ids': null, 'p_child': data.childId});
              await data.refresh(sync: false);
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
                      leading: Icon(rows[i]['read_at'] == null ? Icons.circle : Icons.circle_outlined,
                          size: 12, color: Theme.of(context).colorScheme.primary),
                      title: Text(rows[i]['title'] as String, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text('${rows[i]['body']}\n${timeLabel(rows[i]['created_at'])}'),
                      isThreeLine: true,
                    ),
                  ),
                ),
        ),
      );
}
