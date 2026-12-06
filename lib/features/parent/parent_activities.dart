import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'parent_shell.dart';
import '../../l10n/lang.dart';

class ActivitiesScreen extends ConsumerStatefulWidget {
  const ActivitiesScreen({super.key});
  @override
  ConsumerState<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesData {
  _ActivitiesData(this.acts, this.cats, this.assigns);
  final List<Map<String, dynamic>> acts, cats, assigns;
}

class _ActivitiesScreenState extends ConsumerState<ActivitiesScreen> {
  final _key = GlobalKey<LoaderState<_ActivitiesData>>();
  String? childFilter;

  Future<_ActivitiesData> _load() async {
    final api = Api.instance;
    final acts = (await api.select('activities', order: 'sort_order', ascending: true)).where((a) => a['archived_at'] == null).toList();
    final cats = await api.select('activity_categories', order: 'sort_order', ascending: true);
    final assigns = await api.select('activity_assignments');
    return _ActivitiesData(acts, cats, assigns);
  }

  Future<void> _edit(_ActivitiesData d, [Map<String, dynamic>? a]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(
        builder: (_) => ActivityEditor(activity: a, categories: d.cats,
            assignments: a == null ? [] : d.assigns.where((x) => x['activity_id'] == a['id']).toList())));
    if (saved == true) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    return Loader<_ActivitiesData>(
      key: _key,
      load: _load,
      builder: (context, d, reload) {
        final byCat = <String, List<Map<String, dynamic>>>{};
        final visible = childFilter == null
            ? d.acts
            : d.acts.where((a) => d.assigns.any((x) => x['activity_id'] == a['id'] && x['child_id'] == childFilter && x['is_active'] == true));
        for (final a in visible) {
          byCat.putIfAbsent(a['category_id'] as String, () => []).add(a);
        }
        final prayerIds = d.acts.where((a) => a['prayer_key'] != null).map((a) => a['id']).toList();
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'add-activity',
            onPressed: () => _edit(d),
            icon: const Icon(Icons.add),
            label: Text(Ar.newActivity),
          ),
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
              if (prayerIds.isNotEmpty)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.pause_circle_outline),
                    title: Text(tr('إيقاف أو استئناف أنشطة لطفل', 'Pause or resume a child\'s activities')),
                    subtitle: Text(tr('مثل الصلوات عند العذر، أو الواجبات في الإجازة، بدون أي خصم', 'For example prayers during an excused period, or homework during holidays, with no deduction')),
                    onTap: () => _pauseDialog(d),
                  ),
                ),
              if (fam.children.length > 1)
                Wrap(spacing: 6, runSpacing: 4, children: [
                  ChoiceChip(label: Text('${Ar.allCategories} (${d.acts.length})'), selected: childFilter == null,
                      onSelected: (_) => setState(() => childFilter = null)),
                  for (final k in fam.children)
                    ChoiceChip(label: Text((k['nickname'] ?? k['name']) as String), selected: childFilter == k['id'],
                        onSelected: (_) => setState(() => childFilter = k['id'] as String)),
                ]),
              for (final cat in d.cats.where((c) => byCat.containsKey(c['id']))) ...[
                SectionTitle(cat['name'] as String),
                for (final a in byCat[cat['id']]!)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(iconFor(a['icon'] as String?), color: a['is_active'] == true ? Theme.of(context).colorScheme.primary : Colors.grey),
                      title: Text(a['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        (a['frequency_label'] as String?) ?? Ar.kinds[a['kind']] ?? '',
                        if (a['parent_assisted'] == true) Ar.parentAssisted,
                        fmtStars(a['default_points']),
                        d.assigns.where((x) => x['activity_id'] == a['id'] && x['is_active'] == true)
                            .map((x) => fam.childName(x['child_id'] as String?)).join(tr('، ', ', ')),
                      ].where((x) => x.isNotEmpty).join(' • ')),
                      trailing: a['is_active'] == true ? null : Text(tr('متوقف', 'Paused')),
                      onTap: () => _edit(d, a),
                    ),
                  ),
              ],
              if (d.acts.isEmpty) EmptyView(text: tr('لا توجد أنشطة. أضف نشاطاً جديداً.', 'No activities. Add a new activity.')),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _pauseDialog(_ActivitiesData d) async {
    final kids = ref.read(familyProvider).children;
    String? child = kids.isEmpty ? null : kids.first['id'] as String;
    final chosen = <String>{};
    bool pause = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(tr('إيقاف مؤقت للأنشطة', 'Pause activities')),
          content: SizedBox(
            width: 400,
            child: ListView(shrinkWrap: true, children: [
              DropdownButton<String>(
                isExpanded: true,
                value: child,
                items: [for (final k in kids) DropdownMenuItem(value: k['id'] as String, child: Text(k['name'] as String))],
                onChanged: (v) => setS(() => child = v),
              ),
              SegmentedButton<bool>(
                segments: [ButtonSegment(value: true, label: Text(tr('إيقاف', 'Pause'))), ButtonSegment(value: false, label: Text(tr('استئناف', 'Resume')))],
                selected: {pause},
                onSelectionChanged: (s) => setS(() => pause = s.first),
              ),
              TextButton(
                onPressed: () => setS(() => chosen.addAll(d.acts.where((a) => a['prayer_key'] != null || a['is_mosque_bonus'] == true)
                    .map((a) => a['id'] as String))),
                child: Text(tr('تحديد الصلوات', 'Choose prayers')),
              ),
              for (final a in d.acts)
                CheckboxListTile(
                  dense: true,
                  value: chosen.contains(a['id']),
                  title: Text(a['name'] as String),
                  onChanged: (v) => setS(() => v! ? chosen.add(a['id'] as String) : chosen.remove(a['id'])),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Ar.cancel)),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Ar.confirm)),
          ],
        ),
      ),
    );
    if (ok != true || chosen.isEmpty || child == null || !mounted) return;
    await guard(context, () => Api.instance.rpc('set_activities_paused', {'p_activity_ids': chosen.toList(), 'p_child': child, 'p_paused': pause}),
        success: pause ? tr('تم الإيقاف المؤقت دون أي خصم', 'Paused without any deduction') : tr('تم الاستئناف', 'Resumed'));
    _key.currentState?.reload();
  }
}

class ActivityEditor extends ConsumerStatefulWidget {
  const ActivityEditor({super.key, this.activity, required this.categories, required this.assignments});
  final Map<String, dynamic>? activity;
  final List<Map<String, dynamic>> categories, assignments;
  @override
  ConsumerState<ActivityEditor> createState() => _ActivityEditorState();
}

class _ActivityEditorState extends ConsumerState<ActivityEditor> {
  final _form = GlobalKey<FormState>();
  late final a = widget.activity;
  late final name = TextEditingController(text: a?['name'] as String?);
  late final desc = TextEditingController(text: a?['description'] as String?);
  late final points = TextEditingController(text: '${a?['default_points'] ?? 10}');
  late final maxN = TextEditingController(text: '${a?['max_per_period'] ?? 1}');
  late final target = TextEditingController(text: a?['target_value']?.toString() ?? '');
  late String category = (a?['category_id'] ?? widget.categories.last['id']) as String;
  late String icon = (a?['icon'] ?? 'star') as String;
  late String kind = (a?['kind'] ?? 'once_daily') as String;
  late String period = (a?['period'] ?? 'day') as String;
  late String? unit = a?['target_unit'] as String?;
  late bool approval = (a?['requires_approval'] ?? true) as bool;
  late bool active = (a?['is_active'] ?? true) as bool;
  late bool schoolOnly = (a?['school_days_only'] ?? false) as bool;
  late bool assisted = (a?['parent_assisted'] ?? false) as bool;
  late final freqLabel = TextEditingController(text: a?['frequency_label'] as String?);
  late Set<int> weekdays = {...List<int>.from((a?['weekdays'] ?? <int>[]) as List)};
  late Map<String, TextEditingController> ratingCtl = {
    for (final e in Ar.ratings.keys)
      e: TextEditingController(text: '${(a?['rating_points'] ?? const {'excellent': 20, 'very_good': 15, 'good': 10, 'needs_improvement': 0})[e]}')
  };
  final assigned = <String, TextEditingController>{}; // child -> override
  bool busy = false;

  @override
  void initState() {
    super.initState();
    for (final x in widget.assignments.where((x) => x['is_active'] == true)) {
      assigned[x['child_id'] as String] = TextEditingController(text: x['points_override']?.toString() ?? '');
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => busy = true);
    final ok = await guard(context, () async {
      final data = <String, dynamic>{
        'name': name.text.trim(),
        'description': desc.text.trim().isEmpty ? null : desc.text.trim(),
        'category_id': category,
        'icon': icon,
        'kind': kind,
        'default_points': int.parse(points.text),
        'max_per_period': int.parse(maxN.text),
        'period': switch (kind) {
          'weekly' => 'week',
          'monthly' => 'month',
          'occasional' => 'event',
          'one_time' => 'total',
          _ => period == 'week' || period == 'month' || period == 'event' || period == 'total' ? 'day' : period,
        },
        'parent_assisted': assisted,
        'frequency_label': freqLabel.text.trim(),
        if (kind == 'weekdays') 'weekdays': weekdays.toList(),
        'school_days_only': schoolOnly,
        'target_value': target.text.isEmpty ? null : num.parse(target.text),
        'target_unit': target.text.isEmpty ? null : unit ?? (kind == 'duration' ? 'minutes' : 'times'),
        'requires_approval': approval,
        'is_active': active,
        if (kind == 'evaluated') 'rating_points': {for (final e in ratingCtl.entries) e.key: int.tryParse(e.value.text) ?? 0},
      };
      final id = await Api.instance.rpc<String>('upsert_activity', {'p_id': a?['id'], 'p_data': data});
      await Api.instance.rpc('set_assignments', {
        'p_activity': id,
        'p_assignments': [
          for (final e in assigned.entries) {'child_id': e.key, 'points_override': int.tryParse(e.value.text)},
        ],
      });
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final kids = ref.watch(familyProvider).children;
    final isPrayer = a?['prayer_key'] != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(a == null ? Ar.newActivity : Ar.edit),
        actions: [
          if (a != null)
            IconButton(
              tooltip: Ar.archive,
              icon: const Icon(Icons.archive_outlined),
              onPressed: () async {
                if (!await confirmDialog(context, Ar.archive, tr('سيختفي النشاط من القوائم، ويبقى سجله ونجومه كما هي.', 'The activity will disappear from the lists; its history and stars stay as they are.'))) return;
                if (!context.mounted) return;
                final ok = await guard(context, () async {
                  await Api.instance.rpc('archive_activity', {'p_id': a!['id']});
                  return true;
                });
                if (ok == true && context.mounted) Navigator.pop(context, true);
              },
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: name, decoration: InputDecoration(labelText: tr('اسم النشاط', 'Activity name')),
              validator: (v) => (v ?? '').trim().isEmpty ? Ar.required : null),
          const SizedBox(height: 12),
          TextFormField(controller: desc, maxLines: 2, decoration: InputDecoration(labelText: tr('تعليمات للطفل (اختياري)', 'Instructions for the child (optional)'))),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: category,
            decoration: InputDecoration(labelText: Ar.category),
            items: [for (final c in widget.categories) DropdownMenuItem(value: c['id'] as String, child: Text(c['name'] as String))],
            onChanged: (v) => setState(() => category = v!),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in ['star', 'prayer', 'mosque', 'quran', 'homework', 'study', 'book', 'story', 'heart', 'help', 'home', 'bed',
              'toys', 'tooth', 'health', 'sport', 'food', 'skill', 'screen', 'project'])
              ChoiceChip(label: Icon(iconFor(k), size: 20), selected: icon == k, onSelected: (_) => setState(() => icon = k)),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: kind,
            decoration: InputDecoration(labelText: Ar.activityType),
            items: [
              for (final e in Ar.kinds.entries)
                if (e.key != 'bonus' || kind == 'bonus') DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: isPrayer ? null : (v) => setState(() {
              kind = v!;
              if (kind == 'multi_daily' && maxN.text == '1') maxN.text = '2';
            }),
          ),
          if (kind == 'weekdays') ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, children: [
              for (var i = 0; i < 7; i++)
                FilterChip(label: Text(Ar.weekdays[i]), selected: weekdays.contains(i),
                    onSelected: (v) => setState(() => v ? weekdays.add(i) : weekdays.remove(i))),
            ]),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: points,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: Ar.defaultPoints),
                validator: (v) => int.tryParse(v ?? '') == null ? Ar.required : null,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                controller: maxN,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: '${Ar.maxPerPeriod} ${switch (kind) { 'weekly' => Ar.perWeek, 'monthly' => Ar.perMonth, 'one_time' => Ar.total, _ => Ar.perDay }}'),
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? Ar.required : null,
              ),
            ),
          ]),
          if (kind == 'duration' || kind == 'quantity') ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: target,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: kind == 'duration' ? tr('المدة المطلوبة (دقائق)', 'Required duration (minutes)') : tr('الكمية المطلوبة', 'Required quantity')),
            ),
          ],
          if (kind == 'evaluated') ...[
            SectionTitle(tr('نجوم كل تقييم', 'Stars per rating')),
            for (final e in Ar.ratings.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextFormField(controller: ratingCtl[e.key], keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: e.value)),
              ),
          ],
          SwitchListTile(value: approval, onChanged: (v) => setState(() => approval = v), title: Text(Ar.needsApproval),
              subtitle: approval ? null : Text(tr('سيحصل الطفل على النجوم فور الإرسال', 'The child gets the stars as soon as they submit'))),
          SwitchListTile(value: schoolOnly, onChanged: (v) => setState(() => schoolOnly = v), title: Text(Ar.schoolDaysOnly),
              subtitle: Text(tr('يتوقف تلقائياً في عطلة نهاية الأسبوع والإجازات', 'Pauses automatically at weekends and on holidays'))),
          SwitchListTile(value: assisted, onChanged: (v) => setState(() => assisted = v), title: Text(Ar.parentAssisted),
              subtitle: Text(tr('مناسب للأطفال الصغار: يقوم به الطفل مع ولي الأمر', 'Good for young children: done together with a parent'))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(controller: freqLabel, maxLength: 40,
                decoration: InputDecoration(labelText: Ar.frequencyLabel, hintText: tr('مثال: لكل اختبار، أسبوعي', 'Example: per test, weekly'))),
          ),
          SwitchListTile(value: active, onChanged: (v) => setState(() => active = v), title: Text(Ar.active)),
          SectionTitle(Ar.pointsFor),
          for (final k in kids)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(children: [
                  Checkbox(
                    value: assigned.containsKey(k['id']),
                    onChanged: (v) => setState(() => v! ? assigned[k['id'] as String] = TextEditingController() : assigned.remove(k['id'])),
                  ),
                  Expanded(child: Text((k['nickname'] ?? k['name']) as String, style: const TextStyle(fontWeight: FontWeight.w700))),
                  if (assigned.containsKey(k['id']))
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: assigned[k['id']],
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(isDense: true, hintText: points.text, labelText: tr('نجوم', 'stars')),
                      ),
                    ),
                ]),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(tr('اترك خانة النجوم فارغة لاستخدام القيمة الافتراضية. التعديلات تسري على الإنجازات الجديدة فقط ولا تغيّر السجل السابق.', 'Leave the stars field empty to use the default. Changes apply to new completions only and do not change past history.'),
                style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy ? null : _save, child: Text(Ar.save)),
        ]),
      ),
    );
  }
}
