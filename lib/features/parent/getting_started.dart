import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/plan.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/lang.dart';
import 'parent_activities.dart';
import 'parent_children.dart';
import 'parent_rewards.dart';
import 'parent_shell.dart';
import 'premium_screen.dart';

/// Remembers whether the getting-started guide still has to be shown after setup.
class GettingStarted {
  static const _key = 'guide_pending';
  static Future<void> markPending() async => (await SharedPreferences.getInstance()).setBool(_key, true);
  static Future<bool> isPending() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;
  static Future<void> done() async => (await SharedPreferences.getInstance()).setBool(_key, false);

  static Future<void> open(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(fullscreenDialog: true, builder: (_) => const GettingStartedScreen()));
}

/// Step-by-step guide that helps a new parent create the first activities and rewards and link a child's device.
/// Every step can be skipped, and the whole guide can be closed at any time (it is in Settings to reopen).
class GettingStartedScreen extends ConsumerStatefulWidget {
  const GettingStartedScreen({super.key});
  @override
  ConsumerState<GettingStartedScreen> createState() => _GettingStartedScreenState();
}

class _GettingStartedScreenState extends ConsumerState<GettingStartedScreen> {
  final api = Api.instance;
  int step = 0;
  bool busy = false;
  List<Map<String, dynamic>> acts = [], rewards = [];
  final pickedActs = <String>{}, pickedRewards = <String>{};
  int addedActs = 0, addedRewards = 0;

  // A gentle start: the five prayers plus two everyday habits. Parents can untick or add more.
  static const _suggestedActs = {'fajr', 'dhuhr', 'asr', 'maghrib', 'isha', 'reading', 'tidy_room'};
  static const _suggestedRewards = {'ice_cream', 'family_movie', 'game_time'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        api.select('activity_templates', order: 'sort_order', ascending: true),
        api.select('reward_templates', order: 'sort_order', ascending: true),
      ]);
      final have = await api.select('activities', columns: 'template_key');
      final haveR = await api.select('rewards', columns: 'template_key');
      final installed = {for (final a in [...have, ...haveR]) a['template_key']};
      acts = r[0].where((t) => !installed.contains(t['key'])).toList();
      rewards = r[1].where((t) => !installed.contains(t['key'])).toList();
      pickedActs.addAll(acts.map((t) => t['key'] as String).where(_suggestedActs.contains));
      pickedRewards.addAll(rewards.map((t) => t['key'] as String).where(_suggestedRewards.contains));
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _close() async {
    await GettingStarted.done();
    ref.read(familyProvider).refresh();
    if (mounted) Navigator.pop(context);
  }

  void _next() => setState(() => step++);

  Future<void> _addActivities() async {
    if (pickedActs.isEmpty) {
      _next();
      return;
    }
    setState(() => busy = true);
    final ok = await guard(context, () async {
      final r = Map<String, dynamic>.from(await api.rpc('install_templates', {'p_activity_keys': pickedActs.toList(), 'p_reward_keys': <String>[]}));
      final kids = (await api.select('children', columns: 'id', eq: {'status': 'active'})).map((c) => c['id']).toList();
      final created = await api.select('activities', columns: 'id,template_key', inColumn: 'template_key', inValues: pickedActs.toList());
      for (final a in created) {
        await api.rpc('set_assignments', {'p_activity': a['id'], 'p_assignments': [for (final k in kids) {'child_id': k}]});
      }
      return asInt(r['activities']);
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok != null) {
      addedActs += ok;
      _next();
    }
  }

  Future<void> _addRewards() async {
    if (pickedRewards.isEmpty) {
      _next();
      return;
    }
    setState(() => busy = true);
    final ok = await guard(context,
        () async => Map<String, dynamic>.from(await api.rpc('install_templates', {'p_activity_keys': <String>[], 'p_reward_keys': pickedRewards.toList()})));
    if (!mounted) return;
    setState(() => busy = false);
    if (ok != null) {
      addedRewards += asInt(ok['rewards']);
      _next();
    }
  }

  Future<void> _ownActivity() async {
    final cats = await guard(context, () => api.select('activity_categories', order: 'sort_order', ascending: true));
    if (cats == null || !mounted) return;
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => ActivityEditor(categories: cats, assignments: const [])));
    if (saved == true) setState(() => addedActs++);
  }

  Future<void> _ownReward() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const RewardEditor()));
    if (saved == true) setState(() => addedRewards++);
  }

  @override
  Widget build(BuildContext context) {
    const total = 5;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(tr('دليل البداية', 'Getting started')),
          actions: [TextButton(onPressed: _close, child: Text(tr('تخطي الدليل', 'Skip guide')))],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(6),
            child: LinearProgressIndicator(value: (step + 1) / total, color: Brand.emerald, backgroundColor: Colors.black12),
          ),
        ),
        body: SafeArea(
          child: switch (step) {
            0 => _welcome(),
            1 => _activities(),
            2 => _rewards(),
            3 => _device(),
            _ => _done(),
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- pages
  Widget _page({required String image, required String title, required String body, List<Widget> content = const [],
          required String primary, required VoidCallback? onPrimary, String? secondary, VoidCallback? onSecondary}) =>
      Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), children: [
            Center(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.asset(image, height: 130))),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ...content,
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            if (secondary != null) ...[
              Expanded(child: OutlinedButton(onPressed: busy ? null : onSecondary, child: Text(secondary))),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: busy ? null : onPrimary,
                child: busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(primary),
              ),
            ),
          ]),
        ),
      ]);

  Widget _welcome() => _page(
        image: 'assets/welcome/ali_face.png',
        title: tr('أهلاً! أنا علي 👋', 'Hi! I\'m Ali 👋'),
        body: tr('سأساعدك في 3 خطوات سريعة: أول الأنشطة، أول المكافآت، ثم ربط جهاز طفلك. يمكنك التخطي في أي وقت.',
            'I\'ll help you in 3 quick steps: your first activities, your first rewards, then linking your child\'s device. You can skip at any time.'),
        primary: tr('لنبدأ', 'Let\'s start'),
        onPrimary: _next,
      );

  Widget _activities() {
    final plan = ref.watch(planProvider);
    final core = acts.where((t) => t['pack'] == null).toList();
    final seasonal = acts.where((t) => t['pack'] != null).toList();
    return _page(
      image: 'assets/welcome/ali_face.png',
      title: tr('الخطوة 1: أول الأنشطة', 'Step 1: Your first activities'),
      body: tr('اختر بعض الأنشطة للبداية، وستُضاف لكل أطفالك. يمكنك تعديل النجوم والأطفال لاحقاً من «الأنشطة».',
          'Pick a few activities to start; they are added for all your children. You can change stars and children later in Activities.'),
      content: [
        Wrap(spacing: 8, runSpacing: 8, children: [for (final t in core) _chip(t, pickedActs)]),
        if (seasonal.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(children: [
            const Icon(Icons.workspace_premium, color: Brand.goldDeep),
            const SizedBox(width: 6),
            Text(tr('باقات المواسم (بريميوم)', 'Seasonal packs (Premium)'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in seasonal) _chip(t, pickedActs, locked: !plan.premium),
          ]),
        ],
        const SizedBox(height: 12),
        TextButton.icon(icon: const Icon(Icons.add), label: Text(tr('أنشئ نشاطاً خاصاً بك', 'Create your own activity')), onPressed: _ownActivity),
      ],
      primary: pickedActs.isEmpty ? tr('التالي', 'Next') : tr('أضف ${fmtNum(pickedActs.length)} نشاطاً', 'Add ${pickedActs.length} activities'),
      onPrimary: _addActivities,
      secondary: tr('تخطَّ', 'Skip'),
      onSecondary: _next,
    );
  }

  Widget _rewards() {
    final plan = ref.watch(planProvider);
    final core = rewards.where((t) => t['pack'] == null).toList();
    final seasonal = rewards.where((t) => t['pack'] != null).toList();
    return _page(
      image: 'assets/welcome/ali_bg.jpg',
      title: tr('الخطوة 2: أول المكافآت', 'Step 2: Your first rewards'),
      body: tr('ماذا يمكن لأطفالك أن يستبدلوا بنجومهم؟ اختر بعض المكافآت أو أنشئ مكافأة خاصة.',
          'What can your children swap their stars for? Pick a few rewards or create your own.'),
      content: [
        Wrap(spacing: 8, runSpacing: 8, children: [for (final t in core) _chip(t, pickedRewards, cost: true)]),
        if (seasonal.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final t in seasonal) _chip(t, pickedRewards, cost: true, locked: !plan.premium),
          ]),
        ],
        const SizedBox(height: 12),
        TextButton.icon(icon: const Icon(Icons.add), label: Text(tr('أنشئ مكافأة خاصة', 'Create your own reward')), onPressed: _ownReward),
        if (!plan.premium)
          Text(tr('💡 مع بريميوم يمكنك إضافة صورة حقيقية للمكافأة وتحديد «هدف الحلم».',
                  '💡 With Premium you can add a real photo to a reward and set a "dream goal".'),
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      ],
      primary: pickedRewards.isEmpty ? tr('التالي', 'Next') : tr('أضف ${fmtNum(pickedRewards.length)} مكافآت', 'Add ${pickedRewards.length} rewards'),
      onPrimary: _addRewards,
      secondary: tr('تخطَّ', 'Skip'),
      onSecondary: _next,
    );
  }

  Widget _device() => _page(
        image: 'assets/welcome/ali_face.png',
        title: tr('الخطوة 3: ربط جهاز طفلك', 'Step 3: Link your child\'s device'),
        body: tr('على جهاز طفلك (هاتف أو آيباد): افتح نجومي واختر «جهاز طفل»، ثم أدخل الرمز الذي ستحصل عليه هنا.',
            'On your child\'s device (phone or iPad): open NJOOMI, choose "Child device", then enter the code you get here.'),
        primary: tr('احصل على رمز الربط', 'Get a link code'),
        onPrimary: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const DevicesScreen()));
          if (mounted) _next();
        },
        secondary: tr('لاحقاً', 'Later'),
        onSecondary: _next,
      );

  Widget _done() => _page(
        image: 'assets/welcome/ali_bg.jpg',
        title: tr('كل شيء جاهز! ⭐', 'All set! ⭐'),
        body: [
          if (addedActs > 0) tr('أضفت ${fmtNum(addedActs)} نشاطاً.', 'You added $addedActs activities.'),
          if (addedRewards > 0) tr('أضفت ${fmtNum(addedRewards)} مكافآت.', 'You added $addedRewards rewards.'),
          tr('يمكنك فتح هذا الدليل مرة أخرى من الإعدادات ← دليل البداية.', 'You can open this guide again from Settings > Getting started.'),
        ].join('\n'),
        content: [
          if (ref.watch(planProvider).onFoundingTrial)
            Card(
              color: Brand.gold.withAlpha(90),
              child: ListTile(
                leading: const Icon(Icons.celebration_outlined, color: Brand.emeraldDark),
                title: Text(tr('هدية العائلات المؤسِّسة: بريميوم مجاني ${fmtNum(ref.watch(planProvider).daysLeft ?? 90)} يوماً',
                    'Founding families gift: Premium free for ${ref.watch(planProvider).daysLeft ?? 90} days')),
                onTap: () => showPremium(context),
              ),
            ),
        ],
        primary: tr('ابدأ', 'Start'),
        onPrimary: _close,
      );

  Widget _chip(Map<String, dynamic> t, Set<String> picked, {bool cost = false, bool locked = false}) {
    final key = t['key'] as String;
    final pts = asInt(cost ? t['cost'] : t['default_points']);
    return FilterChip(
      avatar: Icon(locked ? Icons.lock_outline : iconFor(t['icon'] as String?), size: 18),
      label: Text('${t['name']}  ⭐${fmtNum(pts)}'),
      selected: picked.contains(key),
      onSelected: (v) {
        if (locked) {
          showPremium(context, reason: tr('باقات رمضان والعيد ضمن بريميوم.', 'The Ramadan and Eid packs are part of Premium.'));
          return;
        }
        setState(() => v ? picked.add(key) : picked.remove(key));
      },
    );
  }
}
