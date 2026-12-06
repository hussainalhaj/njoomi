import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/media.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import '../child/child_rewards.dart' show RewardImage;
import 'parent_shell.dart';
import '../../l10n/lang.dart';

class RewardsAdminScreen extends ConsumerStatefulWidget {
  const RewardsAdminScreen({super.key});
  @override
  ConsumerState<RewardsAdminScreen> createState() => _RewardsAdminScreenState();
}

class _RewardsAdminScreenState extends ConsumerState<RewardsAdminScreen> {
  final _key = GlobalKey<LoaderState<_RewardsData>>();
  String? category;
  String? childFilter;
  List<String> _cats = [];
  bool selecting = false;
  final selected = <String>{};
  List<Map<String, dynamic>> _shown = [];

  void _toggle(String id) => setState(() => selected.contains(id) ? selected.remove(id) : selected.add(id));

  Future<void> _bulk(String action) async {
    final ids = selected.toList();
    if (ids.isEmpty) return;
    if (action == 'archive' &&
        !await confirmDialog(context, tr('حذف ${ids.length} مكافأة', 'Delete ${ids.length} rewards'),
            tr('ستُزال المكافآت المحددة من المتجر نهائياً، وتبقى الطلبات السابقة في السجل.', 'The selected rewards will be removed from the store permanently; past requests stay in the history.'), destructive: true)) {
      return;
    }
    if (!mounted) return;
    final ok = await guard(context, () async {
      if (action == 'archive') {
        await Api.instance.rpc('archive_rewards', {'p_ids': ids});
      } else {
        await Api.instance.rpc('set_rewards_active', {'p_ids': ids, 'p_active': action == 'show'});
      }
      return true;
    }, success: switch (action) { 'hide' => tr('تم إخفاء ${ids.length} مكافأة', '${ids.length} rewards hidden'), 'show' => tr('تم إظهار ${ids.length} مكافأة', '${ids.length} rewards shown'), _ => tr('تم الحذف', 'Deleted') });
    if (ok == true && mounted) {
      setState(() {
        selected.clear();
        selecting = false;
      });
      _key.currentState?.reload();
    }
  }

  Future<void> _edit([Map<String, dynamic>? r]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => RewardEditor(reward: r, categories: _cats)));
    if (saved == true) _key.currentState?.reload();
  }

  Future<_RewardsData> _load() async {
    final all = await Api.instance.select('rewards', order: 'sort_order', ascending: true);
    final assigns = await Api.instance.select('reward_assignments', columns: 'reward_id,child_id');
    return _RewardsData(all.where((r) => r['archived_at'] == null).toList(), assigns);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        bottomNavigationBar: !selecting
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(children: [
                    Expanded(child: FilledButton.icon(
                        onPressed: selected.isEmpty ? null : () => _bulk('hide'),
                        icon: const Icon(Icons.visibility_off_outlined), label: Text(tr('إخفاء (${selected.length})', 'Hide (${selected.length})')))),
                    const SizedBox(width: 6),
                    Expanded(child: OutlinedButton.icon(
                        onPressed: selected.isEmpty ? null : () => _bulk('show'),
                        icon: const Icon(Icons.visibility_outlined), label: Text(tr('إظهار', 'Show')))),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                        tooltip: Ar.delete,
                        onPressed: selected.isEmpty ? null : () => _bulk('archive'),
                        icon: const Icon(Icons.delete_outline, color: Brand.danger)),
                  ]),
                ),
              ),
        floatingActionButton: selecting ? null : FloatingActionButton.extended(
          heroTag: 'add-reward',
          onPressed: () => _edit(),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(Ar.newReward),
        ),
        body: Loader<_RewardsData>(
          key: _key,
          load: _load,
          builder: (context, d, reload) {
            final kids = ref.watch(familyProvider).children;
            _cats = [];
            for (final r in d.rewards) {
              final c = r['category'] as String?;
              if (c != null && !_cats.contains(c)) _cats.add(c);
            }
            bool forChild(Map<String, dynamic> r) => childFilter == null || r['all_children'] == true ||
                d.assigns.any((x) => x['reward_id'] == r['id'] && x['child_id'] == childFilter);
            final rows = d.rewards.where((r) => forChild(r) && (category == null || r['category'] == category)).toList();
            _shown = rows;
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Brand.gold.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(14)),
                  child: Text(tr('${Ar.basicNeedsNote}\nنصيحة: أضف صورة جذابة لكل مكافأة لتحفيز أطفالك.', '${Ar.basicNeedsNote}\nTip: add an attractive photo to each reward to motivate your children.')),
                ),
                const SizedBox(height: 8),
                if (kids.length > 1)
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    ChoiceChip(label: Text(tr('كل الأبناء', 'All children')), selected: childFilter == null,
                        onSelected: (_) => setState(() => childFilter = null)),
                    for (final k in kids)
                      ChoiceChip(label: Text((k['nickname'] ?? k['name']) as String), selected: childFilter == k['id'],
                          onSelected: (_) => setState(() => childFilter = k['id'] as String)),
                  ]),
                if (_cats.length > 1) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 44,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      Padding(padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(label: Text(Ar.allCategories), selected: category == null,
                              onSelected: (_) => setState(() => category = null))),
                      for (final c in _cats)
                        Padding(padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(label: Text(c), selected: category == c,
                                onSelected: (_) => setState(() => category = c))),
                    ]),
                  ),
                ],
                Row(children: [
                  Text(selecting ? tr('${selected.length} من ${rows.length} محددة', '${selected.length} of ${rows.length} selected') : tr('${rows.length} مكافأة', '${rows.length} rewards'),
                      style: Theme.of(context).textTheme.bodySmall),
                  const Spacer(),
                  if (selecting)
                    TextButton(
                      onPressed: () => setState(() => selected.length == _shown.length
                          ? selected.clear()
                          : selected.addAll(_shown.map((r) => r['id'] as String))),
                      child: Text(selected.length == rows.length && rows.isNotEmpty ? tr('إلغاء الكل', 'Clear all') : tr('تحديد الكل', 'Select all')),
                    ),
                  TextButton.icon(
                    icon: Icon(selecting ? Icons.close : Icons.checklist),
                    label: Text(selecting ? Ar.cancel : tr('تحديد عدة مكافآت', 'Select several rewards')),
                    onPressed: () => setState(() {
                      selecting = !selecting;
                      selected.clear();
                    }),
                  ),
                ]),
                if (rows.isEmpty) EmptyView(text: tr('لا توجد مكافآت. أضف أول مكافأة!', 'No rewards. Add your first reward!')),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 240, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.8),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final r = rows[i];
                    final id = r['id'] as String;
                    final isSel = selected.contains(id);
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      shape: isSel
                          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3))
                          : null,
                      child: InkWell(
                        onTap: () => selecting ? _toggle(id) : _edit(r),
                        onLongPress: () => setState(() {
                          selecting = true;
                          selected.add(id);
                        }),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Stack(children: [
                            RewardImage(reward: r, height: 120),
                            if (r['image_path'] == null)
                              PositionedDirectional(
                                  bottom: 6, end: 6,
                                  child: Chip(visualDensity: VisualDensity.compact, avatar: Icon(Icons.add_a_photo, size: 16),
                                      label: Text(tr('أضف صورة', 'Add photo')))),
                            if (r['is_savings_goal'] == true)
                              PositionedDirectional(top: 6, end: 6,
                                  child: Chip(visualDensity: VisualDensity.compact, label: Text(tr('✨ حلم', '✨ Dream')))),
                            if (r['is_active'] != true)
                              PositionedDirectional(bottom: 6, start: 6,
                                  child: Chip(visualDensity: VisualDensity.compact, avatar: Icon(Icons.visibility_off, size: 16),
                                      label: Text(tr('مخفية', 'Hidden')))),
                            if (selecting)
                              PositionedDirectional(top: 2, start: 2,
                                  child: Checkbox(value: isSel, onChanged: (_) => _toggle(id),
                                      fillColor: WidgetStateProperty.resolveWith(
                                          (s) => s.contains(WidgetState.selected) ? null : Colors.white))),
                          ]),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                            child: Text(r['name'] as String, maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: StarCount(asInt(r['cost']), size: 14)),
                          if (r['inventory'] != null)
                            Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(tr('المتبقي: ${r['inventory']}', 'Left: ${r['inventory']}'),
                                style: Theme.of(context).textTheme.bodySmall)),
                        ]),
                      ),
                    );
                  },
                ),
              ]),
            );
          },
        ),
      );
}

class _RewardsData {
  _RewardsData(this.rewards, this.assigns);
  final List<Map<String, dynamic>> rewards, assigns;
}

class RewardEditor extends ConsumerStatefulWidget {
  const RewardEditor({super.key, this.reward, this.categories = const []});
  final Map<String, dynamic>? reward;
  final List<String> categories;
  @override
  ConsumerState<RewardEditor> createState() => _RewardEditorState();
}

class _RewardEditorState extends ConsumerState<RewardEditor> {
  final _form = GlobalKey<FormState>();
  late final r = widget.reward;
  late final name = TextEditingController(text: r?['name'] as String?);
  late final desc = TextEditingController(text: r?['description'] as String?);
  late final cost = TextEditingController(text: r?['cost']?.toString() ?? '100');
  late final inv = TextEditingController(text: r?['inventory']?.toString() ?? '');
  late final maxPer = TextEditingController(text: r?['max_per_child']?.toString() ?? '');
  late String icon = (r?['icon'] ?? 'gift') as String;
  late bool active = (r?['is_active'] ?? true) as bool;
  late bool needsApproval = (r?['requires_approval'] ?? true) as bool;
  late bool allChildren = (r?['all_children'] ?? true) as bool;
  late final categoryCtl = TextEditingController(text: r?['category'] as String?);
  late final valueQar = TextEditingController(text: r?['value_qar'] == null ? '' : fmtQar(r!['value_qar']));
  late String pricing = (r?['pricing_mode'] ?? 'fixed') as String;
  late bool dream = (r?['is_savings_goal'] ?? false) as bool;

  /// Family rule: cash rewards cost 50 stars per riyal, gifts and outings 30 stars per riyal.
  void _recalc() {
    final v = num.tryParse(valueQar.text);
    if (v == null || pricing == 'fixed') return;
    cost.text = (v * (pricing == 'cash' ? 50 : 30)).round().toString();
  }
  Set<String> eligible = {};
  String? imagePath;
  Uint8List? newImage;
  bool removeImage = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    imagePath = r?['image_path'] as String?;
    if (r != null && r!['all_children'] == false) {
      Api.instance.select('reward_assignments', columns: 'child_id', eq: {'reward_id': r!['id'] as String}).then((rows) {
        if (mounted) setState(() => eligible = rows.map((e) => e['child_id'] as String).toSet());
      });
    }
  }

  Future<void> _pick(ImageSource src) async {
    final bytes = await guard(context, () => pickProcessedPhoto(src, size: 800));
    if (bytes != null) setState(() {
      newImage = bytes;
      removeImage = false;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final fam = ref.read(familyProvider);
    setState(() => busy = true);
    final ok = await guard(context, () async {
      String? path = imagePath;
      if (newImage != null) path = await Media.upload('${fam.familyId}/rewards', newImage!);
      if (removeImage) path = null;
      final data = <String, dynamic>{
        'name': name.text.trim(),
        'description': desc.text.trim().isEmpty ? null : desc.text.trim(),
        'icon': icon,
        'image_path': path,
        'cost': int.parse(cost.text),
        'inventory': inv.text.isEmpty ? null : int.parse(inv.text),
        'max_per_child': maxPer.text.isEmpty ? null : int.parse(maxPer.text),
        'requires_approval': needsApproval,
        'is_active': active,
        'all_children': allChildren,
        'category': categoryCtl.text.trim(),
        'pricing_mode': pricing,
        'value_qar': pricing == 'fixed' || valueQar.text.trim().isEmpty ? null : num.parse(valueQar.text.trim()),
        'is_savings_goal': dream,
      };
      final id = await Api.instance.rpc<String>('upsert_reward', {'p_id': r?['id'], 'p_data': data});
      await Api.instance.rpc('set_reward_children', {'p_reward': id, 'p_all': allChildren, 'p_child_ids': eligible.toList()});
      if ((newImage != null || removeImage) && imagePath != null && imagePath != path) await Media.remove([imagePath!]);
      return true;
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (ok == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final kids = ref.watch(familyProvider).children;
    final preview = Container(
      height: 220,
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFFE7A3), Brand.gold]),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: newImage != null
          ? Image.memory(newImage!, fit: BoxFit.cover, width: double.infinity)
          : (imagePath != null && !removeImage)
              ? RewardImage(reward: {'image_path': imagePath, 'icon': icon, 'name': name.text}, height: 220, radius: 20)
              : Center(child: Icon(iconFor(icon), size: 96, color: Brand.emeraldDark)),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(r == null ? Ar.newReward : Ar.edit),
        actions: [
          if (r != null)
            IconButton(
              tooltip: Ar.archive,
              icon: const Icon(Icons.archive_outlined),
              onPressed: () async {
                if (!await confirmDialog(context, Ar.archive, tr('ستختفي المكافأة من المتجر، وتبقى الطلبات السابقة في السجل.', 'The reward will disappear from the store; past requests stay in the history.'))) return;
                if (!context.mounted) return;
                final ok = await guard(context, () async {
                  await Api.instance.rpc('archive_reward', {'p_id': r!['id']});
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
          preview,
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined), label: Text(tr('من المعرض', 'From gallery')))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined), label: Text(tr('التقاط صورة', 'Take a photo')))),
          ]),
          if (newImage != null || (imagePath != null && !removeImage))
            TextButton.icon(
              onPressed: () => setState(() {
                newImage = null;
                removeImage = true;
              }),
              icon: const Icon(Icons.hide_image_outlined),
              label: Text(tr('إزالة الصورة واستخدام أيقونة', 'Remove photo and use an icon')),
            ),
          const SizedBox(height: 4),
          Text(tr('أيقونة بديلة عند عدم وجود صورة', 'Icon shown when there is no photo'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in ['gift', 'cash', 'savings', 'icecream', 'burger', 'cafe', 'movie', 'game', 'restaurant', 'family', 'book',
              'toy', 'car', 'art', 'shopping', 'package', 'trip', 'flight', 'pool', 'bowling', 'crown', 'sport', 'star'])
              ChoiceChip(label: Icon(iconFor(k), size: 20), selected: icon == k, onSelected: (_) => setState(() => icon = k)),
          ]),
          const SizedBox(height: 16),
          TextFormField(controller: name, decoration: InputDecoration(labelText: Ar.name),
              validator: (v) => (v ?? '').trim().isEmpty ? Ar.required : null),
          const SizedBox(height: 12),
          TextFormField(controller: desc, maxLines: 2, decoration: InputDecoration(labelText: '${Ar.notes} (${Ar.optional})')),
          const SizedBox(height: 12),
          Autocomplete<String>(
            initialValue: TextEditingValue(text: categoryCtl.text),
            optionsBuilder: (v) => widget.categories.where((c) => c.contains(v.text)),
            onSelected: (v) => categoryCtl.text = v,
            fieldViewBuilder: (context, ctl, focus, onSubmit) => TextField(
              controller: ctl,
              focusNode: focus,
              onChanged: (v) => categoryCtl.text = v,
              decoration: InputDecoration(labelText: Ar.rewardCategory, hintText: tr('مثال: الأكل والحلويات', 'Example: food and sweets')),
            ),
          ),
          const SizedBox(height: 12),
          Text(Ar.pricingMode, style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'cash', label: Text(Ar.pricingCash), icon: Icon(Icons.payments_outlined)),
              ButtonSegment(value: 'non_monetary', label: Text(Ar.pricingItem), icon: Icon(Icons.card_giftcard)),
              ButtonSegment(value: 'fixed', label: Text(Ar.pricingFixed), icon: Icon(Icons.star_outline)),
            ],
            selected: {pricing},
            onSelectionChanged: (v) => setState(() {
              pricing = v.first;
              _recalc();
            }),
          ),
          if (pricing != 'fixed') ...[
            const SizedBox(height: 10),
            TextFormField(
              controller: valueQar,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: Ar.valueQar, suffixText: tr('ر.ق', 'QAR'), helperText: Ar.pricingRule, helperMaxLines: 2),
              onChanged: (_) => setState(_recalc),
            ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: cost,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: Ar.cost, prefixIcon: Icon(Icons.star_rounded, color: Brand.gold)),
            validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? tr('أدخل رقماً أكبر من صفر', 'Enter a number greater than zero') : null,
          ),
          if (r != null)
            Padding(padding: EdgeInsets.only(top: 4),
                child: Text(tr('تغيير السعر لا يؤثر على الطلبات الحالية.', 'Changing the price does not affect current requests.'), style: TextStyle(fontSize: 12))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextFormField(controller: inv, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: Ar.inventory))),
            const SizedBox(width: 8),
            Expanded(child: TextFormField(controller: maxPer, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: Ar.maxPerChild))),
          ]),
          SwitchListTile(value: dream, onChanged: (v) => setState(() => dream = v), title: Text(Ar.savingsGoal),
              subtitle: Text(tr('تظهر في أعلى المتجر مع شريط تقدّم يحفّز الطفل على الادخار', 'Shown at the top of the store with a progress bar that motivates the child to save'))),
          SwitchListTile(value: needsApproval, onChanged: (v) => setState(() => needsApproval = v), title: Text(Ar.needsApproval)),
          SwitchListTile(value: active, onChanged: (v) => setState(() => active = v), title: Text(tr('ظاهرة في المتجر', 'Shown in the store'))),
          SwitchListTile(value: allChildren, onChanged: (v) => setState(() => allChildren = v), title: Text(Ar.allChildren)),
          if (!allChildren)
            Wrap(spacing: 6, children: [
              for (final k in kids)
                FilterChip(
                  label: Text((k['nickname'] ?? k['name']) as String),
                  selected: eligible.contains(k['id']),
                  onSelected: (v) => setState(() => v ? eligible.add(k['id'] as String) : eligible.remove(k['id'])),
                ),
            ]),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy ? null : _save,
              child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(Ar.save)),
        ]),
      ),
    );
  }
}
