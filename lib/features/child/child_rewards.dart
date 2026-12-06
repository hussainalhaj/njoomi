import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../core/offline.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'child_shell.dart';
import '../../l10n/lang.dart';

Future<List<Map<String, dynamic>>> loadRewards(String childId) async {
  // A shared device can see rewards of several children; keep only this child's.
  final r = await liveOrCached<List<dynamic>>('rewards-$childId', () async {
    final rows = await Api.instance.select('rewards',
        columns: 'id,name,description,icon,image_path,cost,inventory,available_from,available_to,is_active,'
            'all_children,category,value_qar,pricing_mode,is_savings_goal,max_per_child',
        eq: {'is_active': true}, order: 'sort_order', ascending: true);
    final mine = (await Api.instance.select('reward_assignments', columns: 'reward_id', eq: {'child_id': childId}))
        .map((e) => e['reward_id']).toSet();
    return rows.where((x) => x['all_children'] == true || mine.contains(x['id'])).toList();
  });
  return List<Map<String, dynamic>>.from(r.value.map((e) => Map<String, dynamic>.from(e as Map)));
}

/// Reward picture: the parent's photo when set, otherwise a large icon tile.
class RewardImage extends StatelessWidget {
  const RewardImage({super.key, required this.reward, this.height = 140, this.radius = 20});
  final Map<String, dynamic> reward;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      height: height,
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFFE7A3), Brand.gold]),
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      ),
      child: Center(child: Icon(iconFor(reward['icon'] as String?), size: height * 0.5, color: Brand.emeraldDark)),
    );
    final path = reward['image_path'] as String?;
    if (path == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      child: FutureBuilder<String?>(
        future: Media.signedUrl(path),
        builder: (c, s) => s.data == null
            ? fallback
            : Image.network(s.data!, height: height, width: double.infinity, fit: BoxFit.cover,
                semanticLabel: reward['name'] as String?, errorBuilder: (_, __, ___) => fallback),
      ),
    );
  }
}

class ChildRewards extends StatefulWidget {
  const ChildRewards({super.key, required this.data});
  final ChildData data;
  @override
  State<ChildRewards> createState() => _ChildRewardsState();
}

class _ChildRewardsState extends State<ChildRewards> {
  /// The open category once the child has tapped one (null = all closed). Before any tap, the first category is open.
  String? _open;
  bool _touched = false;
  static const _dreamKey = '__dreams__';

  ChildData get data => widget.data;

  @override
  Widget build(BuildContext context) {
    final available = asInt(data.summary?['available']);
    return Loader<List<Map<String, dynamic>>>(
      key: ValueKey('rewards-${data.childId}'),
      load: () => loadRewards(data.childId),
      builder: (context, rewards, reload) {
        final dreams = rewards.where((r) => r['is_savings_goal'] == true).toList();
        final regular = rewards.where((r) => r['is_savings_goal'] != true).toList();
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final r in regular) {
          groups.putIfAbsent((r['category'] as String?) ?? tr('أخرى', 'Other'), () => []).add(r);
        }
        if (dreams.isNotEmpty) groups[_dreamKey] = dreams;
        final open = _touched ? _open : (groups.isEmpty ? null : groups.keys.first);
        final wide = MediaQuery.sizeOf(context).width >= 700;
        return RefreshIndicator(
          onRefresh: () async {
            await data.refresh();
            await reload();
          },
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(children: [
                  Expanded(child: Text(Ar.rewardStore,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
                  StarCount(available, size: 20),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    icon: const Icon(Icons.history),
                    label: Text(Ar.myRedemptions),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RedemptionHistory(data: data))),
                  ),
                ),
              ),
            ),
            if (rewards.isEmpty)
              SliverFillRemaining(child: EmptyView(text: tr('لا توجد مكافآت بعد. اطلب من ولي أمرك إضافة مكافآت.', 'No rewards yet. Ask your parent to add some.'))),
            // Rewards grouped by category: tap a category to open it; opening one closes the others.
            for (final g in groups.entries) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: CategoryHeader(
                    title: g.key == _dreamKey ? '✨ ${Ar.dreamRewards}' : g.key,
                    subtitle: () {
                      final n = g.value.length;
                      final ready = g.value.where((r) => asInt(r['cost']) <= available &&
                          !(r['inventory'] != null && asInt(r['inventory']) <= 0)).length;
                      return ready > 0 ? tr('$n مكافأة · تقدر تحصل على $ready الآن ⭐', '$n rewards · you can get $ready now ⭐') : tr('$n مكافأة', '$n rewards');
                    }(),
                    open: open == g.key,
                    onTap: () => setState(() {
                      _touched = true;
                      _open = open == g.key ? null : g.key;
                    }),
                  ),
                ),
              ),
              if (open == g.key && g.key == _dreamKey) ...[
                SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(Ar.dreamHint)),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (c, i) => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: _DreamCard(reward: g.value[i], available: available, data: data, onChanged: reload),
                    ),
                    childCount: g.value.length,
                  ),
                ),
              ] else if (open == g.key)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                  // One reward per row on phones; two per row on tablets (iPad). Row height follows the text size.
                  sliver: !wide
                      ? SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (c, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _RewardCard(reward: g.value[i], available: available, data: data, onChanged: reload),
                            ),
                            childCount: g.value.length,
                          ),
                        )
                      : SliverGrid(
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12,
                              mainAxisExtent: 60 + MediaQuery.textScalerOf(context).scale(110)),
                          delegate: SliverChildBuilderDelegate(
                            (c, i) => _RewardCard(reward: g.value[i], available: available, data: data, onChanged: reload),
                            childCount: g.value.length,
                          ),
                        ),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      },
    );
  }
}

/// A tappable category row for the child's lists: title, a short summary line, and an open/closed arrow.
class CategoryHeader extends StatelessWidget {
  const CategoryHeader({super.key, required this.title, required this.subtitle, required this.open, required this.onTap});
  final String title;
  final String subtitle;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      expanded: open,
      child: Material(
        color: open ? scheme.primaryContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800,
                          color: open ? scheme.onPrimaryContainer : scheme.onSurface)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.expand_more, size: 30),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A big, motivating card for a dream reward: picture, how far along the child is, and a goal button.
class _DreamCard extends StatelessWidget {
  const _DreamCard({required this.reward, required this.available, required this.data, required this.onChanged});
  final Map<String, dynamic> reward;
  final int available;
  final ChildData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final cost = asInt(reward['cost']);
    final pct = cost == 0 ? 1.0 : (available / cost).clamp(0.0, 1.0);
    final left = (cost - available).clamp(0, cost).toInt();
    final isGoal = data.summary?['goal']?['reward_id'] == reward['id'];
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Brand.gold, width: 2)),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => RewardDetail(reward: reward, data: data, onChanged: onChanged))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Hero(tag: 'reward-${reward['id']}', child: RewardImage(reward: reward, height: 170)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(reward['name'] as String,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                if (isGoal) Chip(avatar: Icon(Icons.flag, size: 16), label: Text(Ar.myGoal), visualDensity: VisualDensity.compact),
              ]),
              const SizedBox(height: 6),
              StarCount(cost, size: 18),
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: pct, minHeight: 12, backgroundColor: Brand.gold.withValues(alpha: 0.25))),
              const SizedBox(height: 6),
              Text(left == 0 ? Ar.goalReached : '${Ar.goalLeft(left)} (${(pct * 100).round()}%)',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _RewardCard extends StatelessWidget {
  const _RewardCard({required this.reward, required this.available, required this.data, required this.onChanged});
  final Map<String, dynamic> reward;
  final int available;
  final ChildData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final cost = asInt(reward['cost']);
    final short = (cost - available).clamp(0, cost).toInt();
    final out = reward['inventory'] != null && asInt(reward['inventory']) <= 0;
    final progress = cost == 0 ? 1.0 : (available / cost).clamp(0.0, 1.0);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => RewardDetail(reward: reward, data: data, onChanged: onChanged))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 100,
                height: 100,
                child: Hero(tag: 'reward-${reward['id']}', child: RewardImage(reward: reward, height: 100, radius: 0)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(reward['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                StarCount(cost, size: 16),
                const SizedBox(height: 8),
                if (out)
                  Text(Ar.outOfStock, style: TextStyle(color: Brand.danger, fontWeight: FontWeight.w700))
                else if (short > 0) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(value: progress, minHeight: 8,
                          backgroundColor: Brand.gold.withValues(alpha: 0.25))),
                  const SizedBox(height: 4),
                  Text(Ar.needMore(short), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall),
                ] else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                      onPressed: () => redeem(context, reward, data, onChanged),
                      icon: const Icon(Icons.redeem, size: 20),
                      label: Text(Ar.redeem, maxLines: 1),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

Future<void> redeem(BuildContext context, Map<String, dynamic> reward, ChildData data, Future<void> Function() onChanged) async {
  final ok = await confirmDialog(context, Ar.redeem, Ar.confirmRedeem(reward['name'] as String, asInt(reward['cost'])));
  if (!ok || !context.mounted) return;
  if (!data.live) {
    toast(context, Ar.errors['network']!, error: true);   // never redeem while offline
    return;
  }
  // One key per confirmed press: repeated taps / retries cannot create a second request.
  final idem = newIdempotencyKey();
  final r = await guard(context, () async => Map<String, dynamic>.from(await Api.instance.rpc(
      'request_redemption', {'p_child': data.childId, 'p_reward': reward['id'], 'p_idem': idem})));
  if (r != null && context.mounted) {
    toast(context, r['status'] == 'approved' ? tr('تمت الموافقة على مكافأتك!', 'Your reward was approved!') : Ar.redeemSent);
  }
  await data.refresh(sync: false);
  await onChanged();
}

class RewardDetail extends StatelessWidget {
  const RewardDetail({super.key, required this.reward, required this.data, required this.onChanged});
  final Map<String, dynamic> reward;
  final ChildData data;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final available = asInt(data.summary?['available']);
        final cost = asInt(reward['cost']);
        final short = (cost - available).clamp(0, cost).toInt();
        final isGoal = data.summary?['goal']?['reward_id'] == reward['id'];
        final out = reward['inventory'] != null && asInt(reward['inventory']) <= 0;
        return Scaffold(
          appBar: AppBar(title: Text(reward['name'] as String)),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: Hero(tag: 'reward-${reward['id']}', child: RewardImage(reward: reward, height: 260)),
            ),
            const SizedBox(height: 16),
            Text(reward['name'] as String, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            StarCount(cost, size: 24),
            if ((reward['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(reward['description'] as String, style: const TextStyle(fontSize: 16)),
            ],
            if (reward['inventory'] != null) ...[
              const SizedBox(height: 8),
              Text(tr('المتبقي: ${reward['inventory']}', 'Left: ${reward['inventory']}')),
            ],
            const SizedBox(height: 20),
            if (short > 0)
              Text(Ar.needMore(short), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.redeem),
              onPressed: short > 0 || out ? null : () => redeem(context, reward, data, onChanged),
              label: Text(Ar.redeem),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: Icon(isGoal ? Icons.flag : Icons.outlined_flag),
              label: Text(isGoal ? Ar.removeGoal : Ar.setAsGoal),
              onPressed: () async {
                await guard(context, () => Api.instance.rpc('set_child_goal',
                    {'p_child': data.childId, 'p_reward': isGoal ? null : reward['id']}));
                await data.refresh(sync: false);
              },
            ),
          ]),
        );
      },
    );
  }
}

class GoalCard extends StatelessWidget {
  const GoalCard({super.key, required this.data, required this.onChoose});
  final ChildData data;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final g = data.summary?['goal'] as Map?;
    final available = asInt(data.summary?['available']);
    if (g == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.flag_outlined, color: Brand.goldDeep, size: 32),
          title: Text(Ar.chooseGoal, style: TextStyle(fontWeight: FontWeight.w700)),
          trailing: const Icon(Icons.chevron_left),
          onTap: onChoose,
        ),
      );
    }
    final cost = asInt(g['cost']);
    final left = (cost - available).clamp(0, cost).toInt();
    final pct = cost == 0 ? 1.0 : (available / cost).clamp(0.0, 1.0);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(width: 110, height: 130,
            child: RewardImage(reward: Map<String, dynamic>.from(g), height: 130, radius: 0)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${Ar.myGoal}: ${g['name']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(tr('رصيدي: ${fmtStars(available)} • المطلوب: ${fmtStars(cost)}', 'My balance: ${fmtStars(available)} • Needed: ${fmtStars(cost)}'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              ClipRRect(borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: pct, minHeight: 10, backgroundColor: Brand.gold.withValues(alpha: 0.25))),
              const SizedBox(height: 6),
              Text(left == 0 ? Ar.goalReached : '${Ar.goalLeft(left)} (${(pct * 100).round()}%)',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class RedemptionHistory extends StatelessWidget {
  const RedemptionHistory({super.key, required this.data});
  final ChildData data;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(Ar.myRedemptions)),
        body: Loader<List<Map<String, dynamic>>>(
          load: () => Api.instance.select('reward_redemptions', eq: {'child_id': data.childId}, order: 'requested_at', limit: 100),
          builder: (context, rows, reload) => rows.isEmpty
              ? const EmptyView()
              : RefreshIndicator(
                  onRefresh: reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (c, i) {
                      final r = rows[i];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.card_giftcard, color: Brand.goldDeep),
                          title: Text(r['reward_name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${redemptionStatus(r['status'] as String)} • ${timeLabel(r['requested_at'])}'),
                          trailing: r['status'] == 'pending'
                              ? TextButton(
                                  onPressed: () async {
                                    final ok = await confirmDialog(context, Ar.cancelRequest, tr('ستعود النجوم المحجوزة إلى رصيدك.', 'The held stars will return to your balance.'));
                                    if (!ok || !context.mounted) return;
                                    await guard(context, () => Api.instance.rpc('cancel_redemption', {'p_id': r['id']}));
                                    await data.refresh(sync: false);
                                    await reload();
                                  },
                                  child: Text(Ar.cancelRequest))
                              : StarCount(asInt(r['cost']), size: 14),
                        ),
                      );
                    },
                  ),
                ),
        ),
      );
}
