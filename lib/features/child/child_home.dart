import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'child_account.dart';
import 'child_rewards.dart';
import 'child_shell.dart';
import 'child_tasks.dart';
import 'star_blocks.dart';
import '../../l10n/lang.dart';

class ChildHome extends StatelessWidget {
  const ChildHome({super.key, required this.data, required this.onGoTasks, required this.onGoRewards});
  final ChildData data;
  final VoidCallback onGoTasks, onGoRewards;

  @override
  Widget build(BuildContext context) {
    if (data.loading) return const LoadingView();
    if (data.summary == null) return ErrorView(data.error ?? 'unknown', onRetry: data.refresh);
    final s = data.summary!;
    final c = Map<String, dynamic>.from(s['child'] as Map);
    final name = (c['nickname'] ?? c['name']) as String;
    final teen = data.uiMode == 'teen';
    final early = data.uiMode == 'early';
    final scheduled = asInt(s['scheduled_today']);
    final approved = asInt(s['approved_today']);
    final pending = asInt(s['pending_today']);
    final progress = scheduled == 0 ? 0.0 : (approved / scheduled).clamp(0.0, 1.0);
    final acts = List<Map<String, dynamic>>.from(((data.day?['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final prayers = acts.where((a) => a['prayer_key'] != null).toList();

    return RefreshIndicator(
      onRefresh: data.refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        AliCheer(childId: c['id'] as String, progress: progress),
        // header
        Row(children: [
          ChildAvatar(photoPath: c['photo_path'] as String?, preset: c['avatar_preset'] as String?,
              color: c['color'] as String?, size: early ? 72 : 56),
          const SizedBox(width: 12),
          Expanded(
            child: Text(Ar.hello(name),
                style: TextStyle(fontSize: early ? 28 : 24, fontWeight: FontWeight.w800)),
          ),
          IconButton(
            tooltip: Ar.notificationsTitle,
            iconSize: 30,
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => ChildNotifications(data: data))),
            icon: Badge(isLabelVisible: asInt(s['unread']) > 0, label: Text('${s['unread']}'),
                child: const Icon(Icons.notifications_outlined)),
          ),
        ]),
        const SizedBox(height: 16),
        // balance card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Brand.parse(c['color'] as String?), Brand.emeraldDark],
              begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd,
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Ar.yourStars, style: const TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Semantics(
              label: '${Ar.yourStars}: ${fmtStars(s['available'])}',
              excludeSemantics: true,
              child: Row(children: [
                const Icon(Icons.star_rounded, color: Brand.gold, size: 44),
                const SizedBox(width: 6),
                Text(fmtNum(s['available']), style: TextStyle(color: Colors.white, fontSize: early ? 48 : 40, fontWeight: FontWeight.w800)),
                const SizedBox(width: 6),
                Text(Ar.star, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
              ]),
            ),
            if (asInt(s['reserved']) > 0)
              Text(tr('محجوز لطلبات المكافآت: ${fmtStars(s['reserved'])}', 'Held for reward requests: ${fmtStars(s['reserved'])}'), style: const TextStyle(color: Colors.white70)),
            if (!data.live) Text(Ar.offlineCached, style: TextStyle(color: Brand.gold, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(height: 16),
        // daily progress
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(tr('تقدّم اليوم', 'Today\'s progress'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const Spacer(),
                if (asInt(s['streak']) > 1)
                  Chip(avatar: const Icon(Icons.local_fire_department, color: Colors.deepOrange, size: 18),
                      label: Text(Ar.streak(asInt(s['streak'])))),
              ]),
              const SizedBox(height: 10),
              Semantics(
                label: tr('أُنجز $approved من $scheduled', '$approved of $scheduled done'),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(value: progress, minHeight: early ? 18 : 12,
                      backgroundColor: Brand.gold.withValues(alpha: 0.25), color: Brand.emerald),
                ),
              ),
              const SizedBox(height: 12),
              if (!early)
                Row(children: [
                  _mini(context, Icons.check_circle, Ar.completedToday, '$approved', Brand.success),
                  _mini(context, Icons.hourglass_top, Ar.awaitingApproval, '$pending', Brand.warning),
                  _mini(context, Icons.radio_button_unchecked, Ar.remaining,
                      '${(scheduled - approved - pending).clamp(0, 999)}', Theme.of(context).colorScheme.primary),
                  _mini(context, Icons.star_rounded, Ar.starsToday, fmtNum(s['stars_today']), Brand.goldDeep),
                ]),
            ]),
          ),
        ),
        if (prayers.isNotEmpty) ...[
          const SizedBox(height: 12),
          PrayerTracker(prayers: prayers),
        ],
        // goal
        const SizedBox(height: 12),
        GoalCard(data: data, onChoose: onGoRewards),
        if (data.live) GamesCard(childId: c['id'] as String, onStarsChanged: data.refresh),
        if (teen) ...[
          SectionTitle(tr('إحصائياتي', 'My stats')),
          Row(children: [
            Expanded(child: StatTile(label: Ar.lifetimeStars, value: fmtNum(s['lifetime_earned']), icon: Icons.auto_graph)),
            const SizedBox(width: 10),
            Expanded(child: StatTile(label: tr('نجوم مستبدلة', 'Stars redeemed'), value: fmtNum(s['lifetime_redeemed']), icon: Icons.redeem)),
          ]),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: onGoTasks, icon: const Icon(Icons.task_alt), label: Text(tr('مهامي اليوم', 'My tasks today'))),
      ]),
    );
  }

  Widget _mini(BuildContext context, IconData i, String label, String value, Color c) => Expanded(
        child: Semantics(
          label: '$label $value',
          excludeSemantics: true,
          child: Column(children: [
            Icon(i, color: c, size: 22),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}

class PrayerTracker extends StatelessWidget {
  const PrayerTracker({super.key, required this.prayers});
  final List<Map<String, dynamic>> prayers;

  @override
  Widget build(BuildContext context) {
    final done = prayers.where((p) => asInt(p['approved']) > 0).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.mosque, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(Ar.prayerTracker, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('$done / ${prayers.length}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final p in prayers)
              Builder(builder: (_) {
                final st = activityStatus(p);
                final (IconData i, Color col) = switch (st) {
                  'done' => (Icons.star_rounded, Brand.goldDeep),
                  'pending' => (Icons.hourglass_top_rounded, Brand.warning),
                  'excused' || 'not_required' => (Icons.remove_circle_outline, Colors.blueGrey),
                  _ => (Icons.star_border_rounded, Colors.grey),
                };
                final short = (p['name'] as String).replaceFirst('صلاة ', '');
                return Semantics(
                  label: '${p['name']}: ${statusLabel(st)}',
                  excludeSemantics: true,
                  child: Column(children: [Icon(i, color: col, size: 34), Text(short, style: const TextStyle(fontWeight: FontWeight.w700))]),
                );
              }),
          ]),
        ]),
      ),
    );
  }
}


/// Ali, the NJOOMI mascot, cheering the child on (Premium families with the Ali theme on).
class AliCheer extends StatefulWidget {
  const AliCheer({super.key, required this.childId, required this.progress});
  final String childId;
  final double progress;
  @override
  State<AliCheer> createState() => _AliCheerState();
}

class _AliCheerState extends State<AliCheer> {
  static final _cache = <String, bool>{};
  bool show = false;

  @override
  void initState() {
    super.initState();
    show = _cache[widget.childId] ?? false;
    Api.instance.rpc('get_child_theme', {'p_child': widget.childId}).then((r) {
      final v = (r as Map?)?['ali'] == true;
      _cache[widget.childId] = v;
      if (mounted && v != show) setState(() => show = v);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();
    final done = widget.progress >= 1;
    final (img, line) = done
        ? ('assets/welcome/ali_bg.jpg', tr('رائع! جمعت كل نجوم اليوم ⭐', 'Amazing! You collected all of today\'s stars ⭐'))
        : widget.progress > 0
            ? ('assets/welcome/ali_face.png', tr('أحسنت! كمّل، النجوم تنتظرك', 'Well done! Keep going, more stars are waiting'))
            : ('assets/welcome/ali_face.png', tr('يلا نجمع نجوم!', 'Let\'s collect stars!'));
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        ClipRRect(borderRadius: const BorderRadius.horizontal(left: Radius.circular(12), right: Radius.circular(12)),
            child: Image.asset(img, width: 84, height: 84, fit: BoxFit.cover)),
        const SizedBox(width: 12),
        Expanded(child: Text(line, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
      ]),
    );
  }
}
