import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';

const countries = <String, (String, String)>{
  'QA': ('قطر', 'Asia/Qatar'),
  'SA': ('السعودية', 'Asia/Riyadh'),
  'AE': ('الإمارات', 'Asia/Dubai'),
  'KW': ('الكويت', 'Asia/Kuwait'),
  'BH': ('البحرين', 'Asia/Bahrain'),
  'OM': ('عُمان', 'Asia/Muscat'),
  'JO': ('الأردن', 'Asia/Amman'),
  'EG': ('مصر', 'Africa/Cairo'),
  'MA': ('المغرب', 'Africa/Casablanca'),
  'TR': ('تركيا', 'Europe/Istanbul'),
  'GB': ('المملكة المتحدة', 'Europe/London'),
  'US': ('الولايات المتحدة', 'America/New_York'),
};

/// Parent onboarding: family → children → activities → rewards → done.
class SetupWizard extends ConsumerStatefulWidget {
  const SetupWizard({super.key});
  @override
  ConsumerState<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends ConsumerState<SetupWizard> {
  int step = 0;
  bool busy = false;
  final api = Api.instance;

  // step 0
  final familyName = TextEditingController();
  final parentName = TextEditingController();
  String country = 'QA';
  String tz = 'Asia/Qatar';

  // step 1
  final kids = <Map<String, dynamic>>[];

  // step 2/3
  List<Map<String, dynamic>> activityTemplates = [];
  List<Map<String, dynamic>> rewardTemplates = [];
  final chosenActs = <String, Set<int>>{}; // template key -> indexes of kids
  final chosenRewards = <String>{};

  Future<void> _createFamily() async {
    if (familyName.text.trim().isEmpty) {
      toast(context, '${Ar.familyName}: ${Ar.required}', error: true);
      return;
    }
    setState(() => busy = true);
    final ok = await guard(context, () => api.rpc('create_family', {
          'p_name': familyName.text.trim(), 'p_country': country, 'p_time_zone': tz,
          'p_display_name': parentName.text.trim().isEmpty ? null : parentName.text.trim(),
        }));
    if (ok != null) {
      activityTemplates = await api.select('activity_templates', order: 'sort_order', ascending: true);
      rewardTemplates = await api.select('reward_templates', order: 'sort_order', ascending: true);
      setState(() => step = 1);
    }
    setState(() => busy = false);
  }

  Future<void> _saveKids() async {
    if (kids.isEmpty) {
      toast(context, 'أضف طفلاً واحداً على الأقل', error: true);
      return;
    }
    setState(() => busy = true);
    for (final k in kids.where((k) => k['id'] == null)) {
      final id = await guard(context, () => api.rpc<String>('create_child', {'p_data': k}));
      if (id == null) {
        setState(() => busy = false);
        return;
      }
      k['id'] = id;
    }
    // sensible defaults: everyone gets everything except prayers/homework for under-6s
    for (final t in activityTemplates) {
      final key = t['key'] as String;
      chosenActs[key] = {
        for (var i = 0; i < kids.length; i++)
          if (!((t['category_key'] == 'worship' || key == 'homework' || key == 'extra_study') && asInt(kids[i]['age']) < 6) &&
              !(key == 'story' && asInt(kids[i]['age']) > 9))
            i
      };
    }
    chosenRewards.addAll(rewardTemplates.take(6).map((r) => r['key'] as String));
    setState(() {
      busy = false;
      step = 2;
    });
  }

  Future<void> _finish() async {
    setState(() => busy = true);
    final ok = await guard(context, () async {
      final keys = chosenActs.entries.where((e) => e.value.isNotEmpty).map((e) => e.key).toList();
      await api.rpc('install_templates', {'p_activity_keys': keys, 'p_reward_keys': chosenRewards.toList()});
      final acts = await api.select('activities', columns: 'id,template_key');
      for (final a in acts) {
        final idx = chosenActs[a['template_key']];
        if (idx == null || idx.isEmpty) continue;
        await api.rpc('set_assignments', {
          'p_activity': a['id'],
          'p_assignments': [for (final i in idx) {'child_id': kids[i]['id']}],
        });
      }
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) ref.read(sessionProvider.notifier).bootstrap();
  }

  void _toRewards() => setState(() => step = 3);

  @override
  Widget build(BuildContext context) {
    final titles = ['العائلة', 'الأبناء', 'الأنشطة', 'المكافآت'];
    final actions = <VoidCallback>[_createFamily, _saveKids, _toRewards, _finish];
    final pages = <Widget Function()>[_family, _children, _activities, _rewards];
    return Scaffold(
      appBar: AppBar(
        title: Text('${Ar.familySetup} (${step + 1}/4)'),
        actions: [
          if (step == 0)
            TextButton(onPressed: () => ref.read(sessionProvider.notifier).signOut(), child: const Text(Ar.logout)),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Column(children: [
                    Container(height: 6, margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(color: i <= step ? Brand.emerald : Colors.black12,
                            borderRadius: BorderRadius.circular(3))),
                    const SizedBox(height: 4),
                    Text(titles[i], style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
            ]),
          ),
          Expanded(child: pages[step]()),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              if (step > 1)
                Expanded(child: OutlinedButton(onPressed: busy ? null : () => setState(() => step--), child: const Text(Ar.back))),
              if (step > 1) const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: busy ? null : actions[step],
                  child: busy
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : Text(step == 3 ? 'إنهاء الإعداد' : Ar.next),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _family() => ListView(padding: const EdgeInsets.all(20), children: [
        const BrandMark(size: 64),
        const SizedBox(height: 20),
        TextField(controller: familyName, decoration: const InputDecoration(labelText: Ar.familyName, hintText: 'مثال: عائلة أحمد')),
        const SizedBox(height: 14),
        TextField(controller: parentName, decoration: const InputDecoration(labelText: Ar.yourName)),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          value: country,
          decoration: const InputDecoration(labelText: Ar.country),
          items: [for (final e in countries.entries) DropdownMenuItem(value: e.key, child: Text(e.value.$1))],
          onChanged: (v) => setState(() {
            country = v!;
            tz = countries[v]!.$2;
          }),
        ),
        const SizedBox(height: 14),
        TextFormField(
          key: ValueKey(tz),
          initialValue: tz,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: Ar.timeZone, helperText: 'يُحدد بداية اليوم الجديد للأنشطة'),
          onChanged: (v) => tz = v.trim(),
        ),
        const SizedBox(height: 24),
        const Divider(),
        TextButton.icon(
          icon: const Icon(Icons.group_add_outlined),
          label: const Text(Ar.joinAsGuardian),
          onPressed: _joinWithInvite,
        ),
        const SizedBox(height: 8),
        Text(Ar.pointsNoValue, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
      ]);

  Future<void> _joinWithInvite() async {
    final code = await promptText(context, Ar.joinAsGuardian, label: Ar.inviteCode);
    if (code == null || !mounted) return;
    final fid = await guard(context, () => api.rpc('accept_guardian_invite', {
          'p_code': code, 'p_display_name': parentName.text.trim().isEmpty ? null : parentName.text.trim()}));
    if (!mounted) return;
    if (fid == null) {
      toast(context, Ar.errors['INVALID_CODE']!, error: true);
    } else {
      ref.read(sessionProvider.notifier).bootstrap();
    }
  }

  Widget _children() => ListView(padding: const EdgeInsets.all(20), children: [
        const Text('أضف أبناءك. يمكنك تعديل الصور والإعدادات لاحقاً.'),
        const SizedBox(height: 12),
        for (var i = 0; i < kids.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: ChildAvatar(preset: kids[i]['avatar_preset'] as String?, color: kids[i]['color'] as String?, size: 44),
              title: Text(kids[i]['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${Ar.age}: ${kids[i]['age'] ?? '-'}'),
              trailing: kids[i]['id'] == null
                  ? IconButton(tooltip: Ar.delete, icon: const Icon(Icons.close), onPressed: () => setState(() => kids.removeAt(i)))
                  : const Icon(Icons.check_circle, color: Brand.success),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text(Ar.addChild),
          onPressed: () async {
            final k = await showModalBottomSheet<Map<String, dynamic>>(
                context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => ChildForm(index: kids.length));
            if (k != null) setState(() => kids.add(k));
          },
        ),
      ]);

  Widget _activities() {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final t in activityTemplates) {
      groups.putIfAbsent(t['category_key'] as String, () => []).add(t);
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('اختر الأنشطة المناسبة لكل طفل. القيم مقترحة ويمكن تعديلها لاحقاً.'),
      for (final g in groups.values)
        for (final t in g)
          Card(
            margin: const EdgeInsets.only(top: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(iconFor(t['icon'] as String?), color: Brand.emerald),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t['name'] as String, style: const TextStyle(fontWeight: FontWeight.w800))),
                  StarCount(asInt(t['default_points']), size: 14),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < kids.length; i++)
                    FilterChip(
                      label: Text(kids[i]['name'] as String),
                      selected: chosenActs[t['key']]?.contains(i) ?? false,
                      onSelected: (v) => setState(() {
                        final s = chosenActs.putIfAbsent(t['key'] as String, () => <int>{});
                        v ? s.add(i) : s.remove(i);
                      }),
                    ),
                ]),
              ]),
            ),
          ),
    ]);
  }

  Widget _rewards() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('اختر المكافآت الأولى. يمكنك إضافة صور لها وتعديل أسعارها لاحقاً من صفحة المكافآت.'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Brand.gold.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(14)),
          child: const Text(Ar.basicNeedsNote),
        ),
        for (final r in rewardTemplates)
          CheckboxListTile(
            value: chosenRewards.contains(r['key']),
            onChanged: (v) => setState(() => v! ? chosenRewards.add(r['key'] as String) : chosenRewards.remove(r['key'])),
            secondary: Icon(iconFor(r['icon'] as String?), color: Brand.goldDeep),
            title: Text(r['name'] as String),
            subtitle: Text(fmtStars(r['cost'])),
          ),
      ]);
}

/// Name / nickname / age / avatar / colour form used by the wizard and editor.
class ChildForm extends StatefulWidget {
  const ChildForm({super.key, this.initial, this.index = 0, this.extended = false});
  final Map<String, dynamic>? initial;
  final int index;
  /// Also edit interface mode and birth date (profile editing).
  final bool extended;
  @override
  State<ChildForm> createState() => _ChildFormState();
}

class _ChildFormState extends State<ChildForm> {
  late final name = TextEditingController(text: widget.initial?['name'] as String?);
  late final nick = TextEditingController(text: widget.initial?['nickname'] as String?);
  late final age = TextEditingController(text: widget.initial?['age']?.toString());
  late String avatar = (widget.initial?['avatar_preset'] ?? avatarPresets.keys.elementAt(1 + widget.index % 14)) as String;
  late String color = (widget.initial?['color'] ?? Brand.childColors[widget.index % Brand.childColors.length]) as String;
  late String mode = (widget.initial?['ui_mode'] ?? 'standard') as String;
  late String? birth = widget.initial?['birth_date'] as String?;
  final _form = GlobalKey<FormState>();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Form(
          key: _form,
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
            Text(widget.initial == null ? Ar.addChild : Ar.edit, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            TextFormField(controller: name, decoration: const InputDecoration(labelText: Ar.name),
                validator: (v) => (v ?? '').trim().isEmpty ? Ar.required : null),
            const SizedBox(height: 12),
            TextFormField(controller: nick, decoration: const InputDecoration(labelText: '${Ar.nickname} (${Ar.optional})')),
            const SizedBox(height: 12),
            TextFormField(controller: age, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: Ar.age),
                validator: (v) => v != null && v.isNotEmpty && (int.tryParse(v) == null || int.parse(v) > 25) ? 'عمر غير صحيح' : null),
            if (widget.extended) ...[
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cake_outlined),
                title: Text(birth ?? 'تاريخ الميلاد (اختياري)'),
                trailing: birth == null ? null : IconButton(tooltip: Ar.delete, icon: const Icon(Icons.close),
                    onPressed: () => setState(() => birth = null)),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: DateTime(DateTime.now().year - 8),
                      firstDate: DateTime(DateTime.now().year - 25), lastDate: DateTime.now());
                  if (d != null) setState(() => birth = isoDate(d));
                },
              ),
              const Text(Ar.interfaceMode, style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'early', label: Text(Ar.modeEarly)),
                  ButtonSegment(value: 'standard', label: Text(Ar.modeStandard)),
                  ButtonSegment(value: 'teen', label: Text(Ar.modeTeen)),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() => mode = s.first),
              ),
            ],
            const SizedBox(height: 14),
            const Text(Ar.chooseAvatar, style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in avatarPresets.entries)
                InkWell(
                  onTap: () => setState(() => avatar = e.key),
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    width: 52, height: 52,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                        border: Border.all(color: avatar == e.key ? Brand.emerald : Colors.transparent, width: 3)),
                    child: Center(child: Text(e.value, style: const TextStyle(fontSize: 28))),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            const Text(Ar.color, style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 10, children: [
              for (final c in Brand.childColors)
                Semantics(
                  label: 'لون',
                  selected: color == c,
                  child: InkWell(
                    onTap: () => setState(() => color = c),
                    child: CircleAvatar(radius: 20, backgroundColor: Brand.parse(c),
                        child: color == c ? const Icon(Icons.check, color: Colors.white) : null),
                  ),
                ),
            ]),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                Navigator.pop(context, <String, dynamic>{
                  'name': name.text.trim(),
                  'nickname': nick.text.trim().isEmpty ? null : nick.text.trim(),
                  'age': int.tryParse(age.text),
                  'avatar_preset': avatar,
                  'color': color,
                  if (widget.extended) 'ui_mode': mode,
                  if (widget.extended) 'birth_date': birth,
                });
              },
              child: const Text(Ar.save),
            ),
          ]),
        ),
      );
}
