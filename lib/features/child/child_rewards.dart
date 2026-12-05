import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../core/offline.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'child_shell.dart';

Future<List<Map<String, dynamic>>> loadRewards() async {
  final r = await liveOrCached<List<dynamic>>('rewards', () => Api.instance.select('rewards',
      columns: 'id,name,description,icon,image_path,cost,inventory,available_from,available_to,is_active',
      eq: {'is_active': true}, order: 'sort_order', ascending: true));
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

class ChildRewards extends StatelessWidget {
  const ChildRewards({super.key, required this.data});
  final ChildData data;

  @override
  Widget build(BuildContext context) {
    final available = asInt(data.summary?['available']);
    return Loader<List<Map<String, dynamic>>>(
      load: loadRewards,
      builder: (context, rewards, reload) => RefreshIndicator(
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
                  label: const Text(Ar.myRedemptions),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RedemptionHistory(data: data))),
                ),
              ),
            ),
          ),
          if (rewards.isEmpty)
            const SliverFillRemaining(child: EmptyView(text: 'لا توجد مكافآت بعد. اطلب من ولي أمرك إضافة مكافآت.'))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260, mainAxisSpacing: 14, crossAxisSpacing: 14, childAspectRatio: 0.72),
                delegate: SliverChildBuilderDelegate(
                  (c, i) => _RewardCard(reward: rewards[i], available: available, data: data, onChanged: reload),
                  childCount: rewards.length,
                ),
              ),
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
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(
            builder: (_) => RewardDetail(reward: reward, data: data, onChanged: onChanged))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Hero(tag: 'reward-${reward['id']}', child: RewardImage(reward: reward, height: 130)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Text(reward['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: StarCount(cost, size: 16)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: out
                ? const Text(Ar.outOfStock, style: TextStyle(color: Brand.danger, fontWeight: FontWeight.w700))
                : short > 0
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        ClipRRect(borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(value: progress, minHeight: 8,
                                backgroundColor: Brand.gold.withValues(alpha: 0.25))),
                        const SizedBox(height: 4),
                        Text(Ar.needMore(short), style: Theme.of(context).textTheme.bodySmall),
                      ])
                    : FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(40, 44)),
                        onPressed: () => redeem(context, reward, data, onChanged),
                        child: const Text(Ar.redeem),
                      ),
          ),
        ]),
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
    toast(context, r['status'] == 'approved' ? 'تمت الموافقة على مكافأتك!' : Ar.redeemSent);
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
              Text('المتبقي: ${reward['inventory']}'),
            ],
            const SizedBox(height: 20),
            if (short > 0)
              Text(Ar.needMore(short), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.redeem),
              onPressed: short > 0 || out ? null : () => redeem(context, reward, data, onChanged),
              label: const Text(Ar.redeem),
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
          title: const Text(Ar.chooseGoal, style: TextStyle(fontWeight: FontWeight.w700)),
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
              Text('رصيدي: ${fmtStars(available)} • المطلوب: ${fmtStars(cost)}', style: Theme.of(context).textTheme.bodySmall),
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
        appBar: AppBar(title: const Text(Ar.myRedemptions)),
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
                                    final ok = await confirmDialog(context, Ar.cancelRequest, 'ستعود النجوم المحجوزة إلى رصيدك.');
                                    if (!ok || !context.mounted) return;
                                    await guard(context, () => Api.instance.rpc('cancel_redemption', {'p_id': r['id']}));
                                    await data.refresh(sync: false);
                                    await reload();
                                  },
                                  child: const Text(Ar.cancelRequest))
                              : StarCount(asInt(r['cost']), size: 14),
                        ),
                      );
                    },
                  ),
                ),
        ),
      );
}
