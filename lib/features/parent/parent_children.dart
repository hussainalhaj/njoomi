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
import '../child/child_account.dart' show TxTile;
import '../child/child_tasks.dart' show activityStatus;
import 'parent_shell.dart';
import 'setup_wizard.dart' show ChildForm;
import '../../l10n/lang.dart';

class ChildrenScreen extends ConsumerWidget {
  const ChildrenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fam = ref.watch(familyProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-child',
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(Ar.addChild),
        onPressed: () async {
          final k = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, useSafeArea: true,
              builder: (_) => ChildForm(index: fam.children.length));
          if (k == null || !context.mounted) return;
          await guard(context, () => Api.instance.rpc('create_child', {'p_data': k}), success: tr('تمت الإضافة', 'Added'));
          fam.refresh();
        },
      ),
      body: RefreshIndicator(
        onRefresh: fam.refresh,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
          for (final c in fam.children)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                contentPadding: const EdgeInsets.all(10),
                leading: ChildAvatar(photoPath: c['photo_path'] as String?, preset: c['avatar_preset'] as String?, color: c['color'] as String?),
                title: Text((c['nickname'] ?? c['name']) as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                subtitle: Text('${Ar.age}: ${c['age'] ?? '-'} • ${_modeLabel(c['ui_mode'] as String?)}'),
                trailing: StarCount(asInt(c['available']), size: 15),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChildDetailScreen(childId: c['id'] as String))),
              ),
            ),
          if (fam.children.isEmpty) EmptyView(text: tr('لا يوجد أبناء بعد', 'No children yet')),
        ]),
      ),
    );
  }
}

String _modeLabel(String? m) => switch (m) { 'early' => Ar.modeEarly, 'teen' => Ar.modeTeen, _ => Ar.modeStandard };

class ChildDetailScreen extends ConsumerStatefulWidget {
  const ChildDetailScreen({super.key, required this.childId});
  final String childId;
  @override
  ConsumerState<ChildDetailScreen> createState() => _ChildDetailScreenState();
}

class _ChildDetailScreenState extends ConsumerState<ChildDetailScreen> {
  final _key = GlobalKey<LoaderState<_Detail>>();
  late String date;
  final api = Api.instance;

  @override
  void initState() {
    super.initState();
    date = ref.read(familyProvider).today;
  }

  String get cid => widget.childId;

  Future<_Detail> _load() async {
    final s = await api.childSummary(cid);
    final d = await api.rpc<Map<String, dynamic>>('get_child_day', {'p_child': cid, 'p_date': date});
    final tx = await api.select('points_transactions', eq: {'child_id': cid}, order: 'created_at', limit: 60);
    final corrected = tx.where((t) => t['correction_of'] != null).map((t) => t['correction_of'] as String).toSet();
    return _Detail(s, d, tx, corrected);
  }

  Future<void> _reload() async {
    await _key.currentState?.reload();
    ref.read(familyProvider).refresh();
  }

  Future<void> _do(Future<dynamic> Function() f, [String? ok]) async {
    await guard(context, () async {
      await f();
      return true;
    }, success: ok);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    final child = fam.children.where((c) => c['id'] == cid).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(child == null ? '' : (child['nickname'] ?? child['name']) as String),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => _menu(v, child),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(Ar.edit)),
              PopupMenuItem(value: 'pin', child: Text(Ar.childPin)),
              PopupMenuItem(value: 'devices', child: Text(Ar.devices)),
              PopupMenuItem(value: 'archive', child: Text(tr('أرشفة الطفل', 'Archive child'))),
            ],
          ),
        ],
      ),
      body: Loader<_Detail>(
        key: _key,
        load: _load,
        builder: (context, d, reload) {
          final c = Map<String, dynamic>.from(d.summary['child'] as Map);
          final acts = List<Map<String, dynamic>>.from(((d.day['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                Stack(clipBehavior: Clip.none, children: [
                  ChildAvatar(photoPath: c['photo_path'] as String?, preset: c['avatar_preset'] as String?, color: c['color'] as String?, size: 84),
                  PositionedDirectional(
                    bottom: -6, end: -6,
                    child: IconButton.filled(
                      tooltip: Ar.changePhoto,
                      iconSize: 18,
                      icon: const Icon(Icons.photo_camera),
                      onPressed: () => _photo(c),
                    ),
                  ),
                ]),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    StarCount(asInt(d.summary['available']), size: 26),
                    if (asInt(d.summary['reserved']) > 0) Text(tr('محجوز: ${fmtStars(d.summary['reserved'])}', 'Held: ${fmtStars(d.summary['reserved'])}')),
                    Text('${Ar.lifetimeStars}: ${fmtNum(d.summary['lifetime_earned'])}', style: Theme.of(context).textTheme.bodySmall),
                    Text('${Ar.interfaceMode}: ${_modeLabel(c['ui_mode'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ActionChip(avatar: const Icon(Icons.add_circle_outline), label: Text(Ar.addStars), onPressed: () => _manual(true)),
                ActionChip(avatar: const Icon(Icons.remove_circle_outline), label: Text(Ar.deductStars), onPressed: () => _manual(false)),
                ActionChip(avatar: const Icon(Icons.favorite_border), label: Text(Ar.behaviorEval), onPressed: () => _behavior(acts)),
                ActionChip(
                  key: const Key('child-games'),
                  avatar: const Icon(Icons.sports_esports_outlined),
                  label: Text(tr('الألعاب', 'Games')),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (_) => GameSettingsSheet(childId: cid, childName: (c['nickname'] ?? c['name']) as String),
                  ),
                ),
              ]),
              SectionTitle(tr('الأنشطة', 'Activities'), trailing: TextButton.icon(
                icon: const Icon(Icons.calendar_month, size: 18),
                label: Text(dayLabel(date, today: fam.today)),
                onPressed: () async {
                  final t = DateTime.parse(fam.today);
                  final p = await showDatePicker(context: context, initialDate: DateTime.parse(date),
                      firstDate: t.subtract(const Duration(days: 60)), lastDate: t);
                  if (p != null) {
                    setState(() => date = isoDate(p));
                    _key.currentState?.reload();
                  }
                },
              )),
              if (acts.isEmpty) ...[
                EmptyView(text: tr('لا توجد أنشطة مجدولة في هذا اليوم', 'No activities scheduled on this day')),
                Center(
                  child: FilledButton.icon(
                    key: const Key('assign-tasks'),
                    icon: const Icon(Icons.playlist_add_check),
                    label: Text(tr('تعيين مهام لهذا الطفل', 'Assign tasks to this child')),
                    onPressed: () async {
                      final n = await showModalBottomSheet<int>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => AssignTasksSheet(childId: widget.childId),
                      );
                      if (n != null && n > 0 && mounted) {
                        toast(context, tr('تم تعيين $n مهمة', '$n tasks assigned'));
                        _key.currentState?.reload();
                      }
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
              for (final a in acts) _activityRow(a),
              SectionTitle(Ar.pointsHistory),
              if (d.tx.isEmpty) const EmptyView(),
              for (final t in d.tx)
                TxTile(
                  tx: t,
                  trailingExtra: _reversible(t, d.corrected)
                      ? IconButton(tooltip: Ar.reverse, icon: const Icon(Icons.undo, size: 20), onPressed: () => _reverse(t))
                      : null,
                ),
            ]),
          );
        },
      ),
    );
  }

  bool _reversible(Map<String, dynamic> t, Set<String> corrected) =>
      asInt(t['amount']) > 0 &&
      const ['activity_credit', 'daily_bonus', 'achievement_bonus', 'manual_bonus'].contains(t['type']) &&
      !corrected.contains(t['id']);

  Widget _activityRow(Map<String, dynamic> a) {
    final st = activityStatus(a);
    final canRecord = (st == 'available' || st == 'review' || st == 'pending') && a['kind'] != 'evaluated' && a['is_mosque_bonus'] != true;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(iconFor(a['icon'] as String?), color: Theme.of(context).colorScheme.primary),
        title: Text(a['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [StatusChip(st), const SizedBox(width: 8),
          StarCount(asInt(a['points']), size: 13)])),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            switch (v) {
              case 'record':
                await _do(() => api.rpc('record_activity', {'p_child': cid, 'p_activity': a['id'], 'p_idem': newIdempotencyKey(),
                    'p_local_date': date, 'p_details': {}}), tr('تم التسجيل', 'Recorded'));
              case 'mosque':
                await _mosque(a);
              case 'excuse':
                await _do(() => api.rpc('set_day_status', {'p_child': cid, 'p_activity_ids': [a['id']], 'p_date': date, 'p_status': 'excused'}));
              case 'not_required':
                await _do(() => api.rpc('set_day_status', {'p_child': cid, 'p_activity_ids': [a['id']], 'p_date': date, 'p_status': 'not_required'}));
              case 'clear':
                await _do(() => api.rpc('set_day_status', {'p_child': cid, 'p_activity_ids': [a['id']], 'p_date': date, 'p_status': null}));
            }
          },
          itemBuilder: (_) => [
            if (canRecord) PopupMenuItem(value: 'record', child: Text(tr('تسجيل كمنجز', 'Mark as done'))),
            if (a['is_mosque_bonus'] == true) PopupMenuItem(value: 'mosque', child: Text(tr('تسجيل صلاة في المسجد', 'Record a prayer at the mosque'))),
            if (a['day_status'] == null) ...[
              PopupMenuItem(value: 'excuse', child: Text(tr('معذور', 'Excused'))),
              PopupMenuItem(value: 'not_required', child: Text(Ar.stNotRequired)),
            ] else
              PopupMenuItem(value: 'clear', child: Text(tr('إلغاء حالة العذر', 'Remove excuse'))),
          ],
        ),
      ),
    );
  }

  Future<void> _mosque(Map<String, dynamic> mosque) async {
    final day = await api.rpc<Map<String, dynamic>>('get_child_day', {'p_child': cid, 'p_date': date});
    final prayers = List<Map<String, dynamic>>.from(((day['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)))
        .where((p) => p['prayer_key'] != null).toList();
    final used = List<String>.from((mosque['mosque_prayers'] ?? []) as List);
    if (!mounted) return;
    final pid = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(Ar.whichPrayer), children: [
        for (final p in prayers)
          SimpleDialogOption(
            onPressed: used.contains(p['id']) ? null : () => Navigator.pop(c, p['id'] as String),
            child: Text('${p['name']}${used.contains(p['id']) ? ' ✓' : ''}'),
          ),
      ]),
    );
    if (pid == null) return;
    await _do(() => api.rpc('record_activity', {'p_child': cid, 'p_activity': mosque['id'], 'p_idem': newIdempotencyKey(),
        'p_local_date': date, 'p_details': {'prayer_activity_id': pid}}), tr('تم التسجيل', 'Recorded'));
  }

  Future<void> _manual(bool add) async {
    final amount = TextEditingController();
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(add ? Ar.addStars : Ar.deductStars),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: amount, autofocus: true, keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: tr('عدد النجوم', 'Number of stars'))),
          const SizedBox(height: 10),
          TextField(controller: reason, decoration: InputDecoration(labelText: tr('${Ar.reason} (إلزامي)', '${Ar.reason} (required)'))),
          if (!add) Padding(padding: EdgeInsets.only(top: 8),
              child: Text(tr('للتصحيح فقط. لا يمكن أن يصبح الرصيد المتاح سالباً.', 'For corrections only. The available balance cannot go below zero.'), style: TextStyle(fontSize: 12))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Ar.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Ar.confirm)),
        ],
      ),
    );
    final n = int.tryParse(amount.text) ?? 0;
    if (ok != true || n <= 0) return;
    await _do(() => api.rpc('grant_manual_points', {'p_child': cid, 'p_amount': add ? n : -n, 'p_reason': reason.text, 'p_idem': newIdempotencyKey()}),
        tr('تم التسجيل', 'Recorded'));
  }

  Future<void> _reverse(Map<String, dynamic> t) async {
    final reason = await promptText(context, '${Ar.reverse}: ${t['description']}');
    if (reason == null) return;
    await _do(() => api.rpc('reverse_transaction', {'p_tx': t['id'], 'p_reason': reason}), tr('تم التصحيح', 'Corrected'));
  }

  Future<void> _behavior(List<Map<String, dynamic>> acts) async {
    final evalActs = acts.where((a) => a['kind'] == 'evaluated').toList();
    if (evalActs.isEmpty) {
      toast(context, tr('لا يوجد نشاط تقييم سلوك مُسند لهذا الطفل في هذا اليوم', 'No behaviour rating activity is assigned to this child on this day'), error: true);
      return;
    }
    final a = evalActs.first;
    if (asInt(a['approved']) > 0) {
      toast(context, tr('تم تقييم هذا اليوم بالفعل', 'This day has already been rated'));
      return;
    }
    final r = await showModalBottomSheet<(String, List<String>, String)>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => BehaviorSheet(ratingPoints: Map<String, dynamic>.from((a['rating_points'] ?? {}) as Map)),
    );
    if (r == null) return;
    await _do(() => api.rpc('evaluate_behavior', {'p_child': cid, 'p_activity': a['id'], 'p_idem': newIdempotencyKey(),
        'p_rating': r.$1, 'p_categories': r.$2, 'p_note': r.$3.isEmpty ? null : r.$3, 'p_local_date': date}), tr('تم حفظ التقييم', 'Rating saved'));
  }

  Future<void> _photo(Map<String, dynamic> c) async {
    final src = await showModalBottomSheet<ImageSource?>(
      context: context,
      builder: (s) => SafeArea(child: Wrap(children: [
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: Text(tr('من المعرض', 'From gallery')), onTap: () => Navigator.pop(s, ImageSource.gallery)),
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr('التقاط صورة', 'Take a photo')), onTap: () => Navigator.pop(s, ImageSource.camera)),
        if (c['photo_path'] != null)
          ListTile(leading: const Icon(Icons.face), title: Text(tr('استخدام الشخصية الكرتونية بدلاً من الصورة', 'Use the cartoon character instead of a photo')),
              onTap: () => Navigator.pop(s, null)),
      ])),
    );
    if (!mounted) return;
    final fid = ref.read(familyProvider).familyId;
    final old = c['photo_path'] as String?;
    if (src == null) {
      if (old == null) return;
      await _do(() async {
        await api.rpc('update_child', {'p_child': cid, 'p_patch': {'photo_path': null}});
        await Media.remove([old]);
      });
      return;
    }
    final bytes = await guard(context, () => pickProcessedPhoto(src));
    if (bytes == null) return;
    await _do(() async {
      final path = await Media.upload('$fid/children/$cid', bytes);
      await api.rpc('update_child', {'p_child': cid, 'p_patch': {'photo_path': path}});
      if (old != null) await Media.remove([old]);
    }, tr('تم تحديث الصورة', 'Photo updated'));
  }

  Future<void> _menu(String v, Map<String, dynamic>? c) async {
    if (c == null) return;
    switch (v) {
      case 'edit':
        final data = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, useSafeArea: true,
            builder: (_) => ChildForm(initial: c, extended: true));
        if (data != null) await _do(() => api.rpc('update_child', {'p_child': cid, 'p_patch': data}), tr('تم الحفظ', 'Saved'));
      case 'pin':
        final pin = await promptText(context, Ar.childPin, label: tr('4 إلى 6 أرقام (اتركه فارغاً لإزالة الرمز)', '4 to 6 digits (leave empty to remove the PIN)'),
            requiredField: false, keyboard: TextInputType.number);
        if (pin == null) return;
        await _do(() => api.rpc('set_child_pin', {'p_child': cid, 'p_pin': pin.isEmpty ? null : pin}),
            pin.isEmpty ? tr('أُزيل الرمز', 'PIN removed') : tr('تم حفظ الرمز', 'PIN saved'));
      case 'devices':
        if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => DevicesScreen(initialChild: cid)));
      case 'archive':
        if (!await confirmDialog(context, tr('أرشفة الطفل', 'Archive child'),
            tr('سيُخفى الطفل ويُلغى وصول أجهزته. تبقى بياناته وسجله محفوظة ويمكن تصديرها.', 'The child will be hidden and their devices lose access. Their data and history are kept and can be exported.'), destructive: true)) return;
        await _do(() => api.rpc('update_child', {'p_child': cid, 'p_patch': {'status': 'archived'}}));
        if (mounted) Navigator.pop(context);
    }
  }
}

class _Detail {
  _Detail(this.summary, this.day, this.tx, this.corrected);
  final Map<String, dynamic> summary, day;
  final List<Map<String, dynamic>> tx;
  final Set<String> corrected;
}

class BehaviorSheet extends StatefulWidget {
  const BehaviorSheet({super.key, required this.ratingPoints});
  final Map<String, dynamic> ratingPoints;
  @override
  State<BehaviorSheet> createState() => _BehaviorSheetState();
}

class _BehaviorSheetState extends State<BehaviorSheet> {
  String? rating;
  final cats = <String>{};
  final note = TextEditingController();

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(20), children: [
          Text(Ar.behaviorEval, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(tr('تقييم داعم وإيجابي. لا يتم خصم أي نجوم سابقة.', 'A supportive, positive rating. No earlier stars are deducted.')),
          const SizedBox(height: 12),
          for (final e in Ar.ratings.entries)
            RadioListTile<String>(
              value: e.key,
              groupValue: rating,
              onChanged: (v) => setState(() => rating = v),
              title: Text(e.value),
              secondary: StarCount(asInt(widget.ratingPoints[e.key]), size: 14),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in Ar.behaviorCategories)
              FilterChip(label: Text(c), selected: cats.contains(c), onSelected: (v) => setState(() => v ? cats.add(c) : cats.remove(c))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: note, decoration: InputDecoration(labelText: tr('كلمة تشجيع للطفل (اختياري)', 'A word of encouragement for the child (optional)'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: rating == null ? null : () => Navigator.pop(context, (rating!, cats.toList(), note.text.trim())),
            child: Text(Ar.save),
          ),
        ]),
      );
}

/// Pairing codes and authorised child devices.
class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key, this.initialChild});
  final String? initialChild;
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  final _key = GlobalKey<LoaderState<List<Map<String, dynamic>>>>();

  Future<void> _newCode() async {
    final kids = ref.read(familyProvider).children;
    final sel = <String>{if (widget.initialChild != null) widget.initialChild!};
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text(tr('لمن هذا الجهاز؟', 'Who is this device for?')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('اختر طفلاً واحداً لجهازه الخاص، أو عدة أطفال لجهاز عائلي مشترك.', 'Choose one child for their own device, or several children for a shared family device.')),
            for (final k in kids)
              CheckboxListTile(
                value: sel.contains(k['id']),
                title: Text((k['nickname'] ?? k['name']) as String),
                onChanged: (v) => setS(() => v! ? sel.add(k['id'] as String) : sel.remove(k['id'])),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(Ar.cancel)),
            FilledButton(onPressed: sel.isEmpty ? null : () => Navigator.pop(c, sel), child: Text(Ar.newPairingCode)),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final r = await guard(context, () => Api.instance.rpc<Map<String, dynamic>>('create_pairing_code', {'p_child_ids': chosen.toList(), 'p_label': null}));
    if (r == null || !mounted) return;
    final exp = DateTime.parse(r['expires_at'] as String).toLocal();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Ar.pairingCode),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(r['code'] as String, textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 6)),
          const SizedBox(height: 8),
          Text(Ar.codeValid('${exp.hour.toString().padLeft(2, '0')}:${exp.minute.toString().padLeft(2, '0')}')),
          const SizedBox(height: 8),
          Text(tr('على جهاز الطفل: افتح نجومي ← جهاز طفل ← أدخل الرمز.', 'On the child\'s device: open NJOOMI → Child → enter the code.'), textAlign: TextAlign.center),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(Ar.done))],
      ),
    );
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    return Scaffold(
      appBar: AppBar(title: Text(Ar.devices)),
      floatingActionButton: FloatingActionButton.extended(onPressed: _newCode, icon: const Icon(Icons.qr_code_2), label: Text(Ar.newPairingCode)),
      body: Loader<List<Map<String, dynamic>>>(
        key: _key,
        load: () => Api.instance.select('child_devices', order: 'created_at', limit: 200),
        builder: (context, rows, reload) {
          final byUser = <String, List<Map<String, dynamic>>>{};
          for (final r in rows.where((r) => r['revoked_at'] == null)) {
            byUser.putIfAbsent(r['user_id'] as String, () => []).add(r);
          }
          if (byUser.isEmpty) return EmptyView(text: tr('لا توجد أجهزة مرتبطة', 'No linked devices'), icon: Icons.phonelink_off);
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final e in byUser.entries)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: Icon(e.value.length > 1 ? Icons.tablet_android : Icons.phone_android),
                  title: Text(e.value.map((d) => fam.childName(d['child_id'] as String?)).join(tr('، ', ', '))),
                  subtitle: Text(tr('${e.value.first['device_label'] ?? 'جهاز'} • آخر استخدام: ${timeLabel(e.value.first['last_seen_at'] ?? e.value.first['created_at'])}', '${e.value.first['device_label'] ?? 'Device'} • Last used: ${timeLabel(e.value.first['last_seen_at'] ?? e.value.first['created_at'])}')),
                  trailing: TextButton(
                    onPressed: () async {
                      if (!await confirmDialog(context, Ar.revoke, tr('سيفقد هذا الجهاز الوصول فوراً.', 'This device will lose access immediately.'), destructive: true)) return;
                      if (!context.mounted) return;
                      await guard(context, () => Api.instance.rpc('revoke_device', {'p_user': e.key}), success: tr('تم إلغاء الوصول', 'Access removed'));
                      reload();
                    },
                    child: Text(Ar.revoke, style: TextStyle(color: Brand.danger)),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}


/// Pick the family's tasks for one child (UAT NJM-033): grouped by category, select all in one tap.
class AssignTasksSheet extends StatefulWidget {
  const AssignTasksSheet({super.key, required this.childId});
  final String childId;
  @override
  State<AssignTasksSheet> createState() => _AssignTasksSheetState();
}

class _AssignTasksSheetState extends State<AssignTasksSheet> {
  final _chosen = <String>{};
  bool _busy = false;

  Future<(List<Map<String, dynamic>>, Map<String, String>)> _load() async {
    final api = Api.instance;
    final r = await Future.wait([
      api.select('activities', order: 'sort_order', ascending: true),
      api.select('activity_categories', order: 'sort_order', ascending: true),
    ]);
    final acts = r[0].where((a) => a['archived_at'] == null && a['is_active'] != false).toList();
    final cats = {for (final c in r[1]) c['id'] as String: (c['name'] ?? '') as String};
    return (acts, cats);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final n = await guard(context, () => Api.instance.rpc<int>('assign_activities_to_child',
        {'p_child': widget.childId, 'p_activity_ids': _chosen.toList()}));
    if (!mounted) return;
    setState(() => _busy = false);
    if (n != null) Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        builder: (c, sc) => Loader<(List<Map<String, dynamic>>, Map<String, String>)>(
          load: _load,
          builder: (context, data, _) {
            final (acts, cats) = data;
            final groups = <String, List<Map<String, dynamic>>>{};
            for (final a in acts) {
              groups.putIfAbsent(cats[a['category_id']] ?? tr('أخرى', 'Other'), () => []).add(a);
            }
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Row(children: [
                  Expanded(child: Text(tr('اختر المهام', 'Choose tasks'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                  Text(tr('${_chosen.length} مختارة', '${_chosen.length} selected')),
                ]),
              ),
              if (acts.isEmpty)
                Expanded(child: EmptyView(text: tr('لا توجد مهام في العائلة بعد. أضفها من شاشة الأنشطة.', 'There are no tasks in the family yet. Add them from the Activities screen.')))
              else
                Expanded(
                  child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
                    for (final g in groups.entries) ...[
                      CheckboxListTile(
                        value: g.value.every((a) => _chosen.contains(a['id'])),
                        onChanged: (v) => setState(() {
                          for (final a in g.value) {
                            v == true ? _chosen.add(a['id'] as String) : _chosen.remove(a['id']);
                          }
                        }),
                        title: Text(g.key, style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(tr('${g.value.length} مهمة • اختيار الكل', '${g.value.length} tasks • select all')),
                      ),
                      for (final a in g.value)
                        CheckboxListTile(
                          contentPadding: const EdgeInsetsDirectional.only(start: 32, end: 16),
                          value: _chosen.contains(a['id']),
                          onChanged: (v) => setState(() =>
                              v == true ? _chosen.add(a['id'] as String) : _chosen.remove(a['id'])),
                          secondary: Icon(iconFor(a['icon'] as String?), color: Theme.of(context).colorScheme.primary),
                          title: Text(a['name'] as String),
                        ),
                      const Divider(),
                    ],
                  ]),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy || _chosen.isEmpty ? null : _save,
                      child: Text(_chosen.isEmpty ? tr('اختر مهمة واحدة على الأقل', 'Choose at least one task') : tr('تعيين ${_chosen.length} مهمة', 'Assign ${_chosen.length} tasks')),
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}


/// Per-child game settings: on/off and how many bonus stars a day (Premium).
class GameSettingsSheet extends StatefulWidget {
  const GameSettingsSheet({super.key, required this.childId, required this.childName});
  final String childId, childName;
  @override
  State<GameSettingsSheet> createState() => _GameSettingsSheetState();
}

class _GameSettingsSheetState extends State<GameSettingsSheet> {
  Map<String, dynamic>? s;
  bool on = true, busy = false;
  double stars = 3;

  @override
  void initState() {
    super.initState();
    Api.instance.rpc<Map>('game_status', {'p_child': widget.childId}).then((r) {
      if (!mounted) return;
      setState(() {
        s = Map<String, dynamic>.from(r);
        on = s!['enabled'] == true;
        stars = asInt(s!['daily_stars']).toDouble();
      });
    }).catchError((e) {
      if (mounted) toast(context, mapError(e).message, error: true);
    });
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final ok = await guard(context, () => Api.instance.rpc('set_child_game',
        {'p_child': widget.childId, 'p_enabled': on, 'p_daily_stars': stars.round()}).then((_) => true),
        success: tr('تم الحفظ', 'Saved'));
    if (!mounted) return;
    setState(() => busy = false);
    if (ok != null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final st = s;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: st == null
          ? const SizedBox(height: 160, child: LoadingView())
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Image.asset('assets/welcome/ali_face.png', width: 48, height: 48),
                const SizedBox(width: 12),
                Expanded(child: Text(tr('ألعاب ${widget.childName}', '${widget.childName}\'s games'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 8),
              Text(tr('مكعبات علي: لعبة ترتيب قطع. كل ${st['lines_per_star']} صفوف يكملها الطفل تعطيه نجمة إضافية، حتى الحد اليومي الذي تختاره.',
                  'Ali\'s Star Blocks: a block puzzle. Every ${st['lines_per_star']} lines your child clears earns a bonus star, up to the daily limit you choose.')),
              const SizedBox(height: 12),
              if (st['premium'] != true) ...[
                Card(child: ListTile(
                  leading: const Icon(Icons.workspace_premium, color: Brand.goldDeep),
                  title: Text(tr('الألعاب ضمن نجومي بريميوم', 'Games are part of NJOOMI Premium')),
                  subtitle: Text(tr('اشترك لتشغيلها لأطفالك.', 'Subscribe to turn them on for your children.')),
                  onTap: () => onPremiumRequired?.call(),
                )),
              ] else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: on,
                  onChanged: (v) => setState(() => on = v),
                  title: Text(tr('السماح بالألعاب', 'Allow games')),
                  subtitle: Text(on ? tr('تظهر بطاقة "العب مع علي" في صفحته', 'The "Play with Ali" card shows on their home') : tr('الألعاب مخفية', 'Games are hidden')),
                ),
                const SizedBox(height: 4),
                Text(stars.round() == 0
                    ? tr('بدون نجوم: اللعب للمتعة فقط', 'No stars: play just for fun')
                    : tr('نجوم اللعب في اليوم: ${stars.round()}', 'Game stars per day: ${stars.round()}'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Slider(value: stars, min: 0, max: 10, divisions: 10, label: '${stars.round()}',
                    onChanged: on ? (v) => setState(() => stars = v) : null),
                Text(tr('اليوم: ${st['stars_today']} نجوم من اللعب · ${st['games_today']} ألعاب', 'Today: ${st['stars_today']} game stars · ${st['games_today']} games'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 16),
                FilledButton(onPressed: busy ? null : _save, child: Text(tr('حفظ', 'Save'))),
              ],
            ]),
    );
  }
}
