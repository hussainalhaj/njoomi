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

class ChildrenScreen extends ConsumerWidget {
  const ChildrenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fam = ref.watch(familyProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-child',
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text(Ar.addChild),
        onPressed: () async {
          final k = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, useSafeArea: true,
              builder: (_) => ChildForm(index: fam.children.length));
          if (k == null || !context.mounted) return;
          await guard(context, () => Api.instance.rpc('create_child', {'p_data': k}), success: 'تمت الإضافة');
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
          if (fam.children.isEmpty) const EmptyView(text: 'لا يوجد أبناء بعد'),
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
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text(Ar.edit)),
              PopupMenuItem(value: 'pin', child: Text(Ar.childPin)),
              PopupMenuItem(value: 'devices', child: Text(Ar.devices)),
              PopupMenuItem(value: 'archive', child: Text('أرشفة الطفل')),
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
                    if (asInt(d.summary['reserved']) > 0) Text('محجوز: ${fmtStars(d.summary['reserved'])}'),
                    Text('${Ar.lifetimeStars}: ${fmtNum(d.summary['lifetime_earned'])}', style: Theme.of(context).textTheme.bodySmall),
                    Text('${Ar.interfaceMode}: ${_modeLabel(c['ui_mode'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ActionChip(avatar: const Icon(Icons.add_circle_outline), label: const Text(Ar.addStars), onPressed: () => _manual(true)),
                ActionChip(avatar: const Icon(Icons.remove_circle_outline), label: const Text(Ar.deductStars), onPressed: () => _manual(false)),
                ActionChip(avatar: const Icon(Icons.favorite_border), label: const Text(Ar.behaviorEval), onPressed: () => _behavior(acts)),
              ]),
              SectionTitle('الأنشطة', trailing: TextButton.icon(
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
                const EmptyView(text: 'لا توجد أنشطة مجدولة في هذا اليوم'),
                Center(
                  child: FilledButton.icon(
                    key: const Key('assign-tasks'),
                    icon: const Icon(Icons.playlist_add_check),
                    label: const Text('تعيين مهام لهذا الطفل'),
                    onPressed: () async {
                      final n = await showModalBottomSheet<int>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (_) => AssignTasksSheet(childId: widget.childId),
                      );
                      if (n != null && n > 0 && mounted) {
                        toast(context, 'تم تعيين $n مهمة');
                        _key.currentState?.reload();
                      }
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
              for (final a in acts) _activityRow(a),
              const SectionTitle(Ar.pointsHistory),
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
                    'p_local_date': date, 'p_details': {}}), 'تم التسجيل');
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
            if (canRecord) const PopupMenuItem(value: 'record', child: Text('تسجيل كمنجز')),
            if (a['is_mosque_bonus'] == true) const PopupMenuItem(value: 'mosque', child: Text('تسجيل صلاة في المسجد')),
            if (a['day_status'] == null) ...[
              const PopupMenuItem(value: 'excuse', child: Text('معذور')),
              const PopupMenuItem(value: 'not_required', child: Text(Ar.stNotRequired)),
            ] else
              const PopupMenuItem(value: 'clear', child: Text('إلغاء حالة العذر')),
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
      builder: (c) => SimpleDialog(title: const Text(Ar.whichPrayer), children: [
        for (final p in prayers)
          SimpleDialogOption(
            onPressed: used.contains(p['id']) ? null : () => Navigator.pop(c, p['id'] as String),
            child: Text('${p['name']}${used.contains(p['id']) ? ' ✓' : ''}'),
          ),
      ]),
    );
    if (pid == null) return;
    await _do(() => api.rpc('record_activity', {'p_child': cid, 'p_activity': mosque['id'], 'p_idem': newIdempotencyKey(),
        'p_local_date': date, 'p_details': {'prayer_activity_id': pid}}), 'تم التسجيل');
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
              inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'عدد النجوم')),
          const SizedBox(height: 10),
          TextField(controller: reason, decoration: const InputDecoration(labelText: '${Ar.reason} (إلزامي)')),
          if (!add) const Padding(padding: EdgeInsets.only(top: 8),
              child: Text('للتصحيح فقط. لا يمكن أن يصبح الرصيد المتاح سالباً.', style: TextStyle(fontSize: 12))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text(Ar.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text(Ar.confirm)),
        ],
      ),
    );
    final n = int.tryParse(amount.text) ?? 0;
    if (ok != true || n <= 0) return;
    await _do(() => api.rpc('grant_manual_points', {'p_child': cid, 'p_amount': add ? n : -n, 'p_reason': reason.text, 'p_idem': newIdempotencyKey()}),
        'تم التسجيل');
  }

  Future<void> _reverse(Map<String, dynamic> t) async {
    final reason = await promptText(context, '${Ar.reverse}: ${t['description']}');
    if (reason == null) return;
    await _do(() => api.rpc('reverse_transaction', {'p_tx': t['id'], 'p_reason': reason}), 'تم التصحيح');
  }

  Future<void> _behavior(List<Map<String, dynamic>> acts) async {
    final evalActs = acts.where((a) => a['kind'] == 'evaluated').toList();
    if (evalActs.isEmpty) {
      toast(context, 'لا يوجد نشاط تقييم سلوك مُسند لهذا الطفل في هذا اليوم', error: true);
      return;
    }
    final a = evalActs.first;
    if (asInt(a['approved']) > 0) {
      toast(context, 'تم تقييم هذا اليوم بالفعل');
      return;
    }
    final r = await showModalBottomSheet<(String, List<String>, String)>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => BehaviorSheet(ratingPoints: Map<String, dynamic>.from((a['rating_points'] ?? {}) as Map)),
    );
    if (r == null) return;
    await _do(() => api.rpc('evaluate_behavior', {'p_child': cid, 'p_activity': a['id'], 'p_idem': newIdempotencyKey(),
        'p_rating': r.$1, 'p_categories': r.$2, 'p_note': r.$3.isEmpty ? null : r.$3, 'p_local_date': date}), 'تم حفظ التقييم');
  }

  Future<void> _photo(Map<String, dynamic> c) async {
    final src = await showModalBottomSheet<ImageSource?>(
      context: context,
      builder: (s) => SafeArea(child: Wrap(children: [
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('من المعرض'), onTap: () => Navigator.pop(s, ImageSource.gallery)),
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('التقاط صورة'), onTap: () => Navigator.pop(s, ImageSource.camera)),
        if (c['photo_path'] != null)
          ListTile(leading: const Icon(Icons.face), title: const Text('استخدام الشخصية الكرتونية بدلاً من الصورة'),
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
    }, 'تم تحديث الصورة');
  }

  Future<void> _menu(String v, Map<String, dynamic>? c) async {
    if (c == null) return;
    switch (v) {
      case 'edit':
        final data = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, useSafeArea: true,
            builder: (_) => ChildForm(initial: c, extended: true));
        if (data != null) await _do(() => api.rpc('update_child', {'p_child': cid, 'p_patch': data}), 'تم الحفظ');
      case 'pin':
        final pin = await promptText(context, Ar.childPin, label: '4 إلى 6 أرقام (اتركه فارغاً لإزالة الرمز)',
            requiredField: false, keyboard: TextInputType.number);
        if (pin == null) return;
        await _do(() => api.rpc('set_child_pin', {'p_child': cid, 'p_pin': pin.isEmpty ? null : pin}),
            pin.isEmpty ? 'أُزيل الرمز' : 'تم حفظ الرمز');
      case 'devices':
        if (mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => DevicesScreen(initialChild: cid)));
      case 'archive':
        if (!await confirmDialog(context, 'أرشفة الطفل',
            'سيُخفى الطفل ويُلغى وصول أجهزته. تبقى بياناته وسجله محفوظة ويمكن تصديرها.', destructive: true)) return;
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
          const Text(Ar.behaviorEval, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('تقييم داعم وإيجابي. لا يتم خصم أي نجوم سابقة.'),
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
          TextField(controller: note, decoration: const InputDecoration(labelText: 'كلمة تشجيع للطفل (اختياري)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: rating == null ? null : () => Navigator.pop(context, (rating!, cats.toList(), note.text.trim())),
            child: const Text(Ar.save),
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
          title: const Text('لمن هذا الجهاز؟'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('اختر طفلاً واحداً لجهازه الخاص، أو عدة أطفال لجهاز عائلي مشترك.'),
            for (final k in kids)
              CheckboxListTile(
                value: sel.contains(k['id']),
                title: Text((k['nickname'] ?? k['name']) as String),
                onChanged: (v) => setS(() => v! ? sel.add(k['id'] as String) : sel.remove(k['id'])),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text(Ar.cancel)),
            FilledButton(onPressed: sel.isEmpty ? null : () => Navigator.pop(c, sel), child: const Text(Ar.newPairingCode)),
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
        title: const Text(Ar.pairingCode),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(r['code'] as String, textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 6)),
          const SizedBox(height: 8),
          Text(Ar.codeValid('${exp.hour.toString().padLeft(2, '0')}:${exp.minute.toString().padLeft(2, '0')}')),
          const SizedBox(height: 8),
          const Text('على جهاز الطفل: افتح نجومي ← جهاز طفل ← أدخل الرمز.', textAlign: TextAlign.center),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text(Ar.done))],
      ),
    );
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(Ar.devices)),
      floatingActionButton: FloatingActionButton.extended(onPressed: _newCode, icon: const Icon(Icons.qr_code_2), label: const Text(Ar.newPairingCode)),
      body: Loader<List<Map<String, dynamic>>>(
        key: _key,
        load: () => Api.instance.select('child_devices', order: 'created_at', limit: 200),
        builder: (context, rows, reload) {
          final byUser = <String, List<Map<String, dynamic>>>{};
          for (final r in rows.where((r) => r['revoked_at'] == null)) {
            byUser.putIfAbsent(r['user_id'] as String, () => []).add(r);
          }
          if (byUser.isEmpty) return const EmptyView(text: 'لا توجد أجهزة مرتبطة', icon: Icons.phonelink_off);
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final e in byUser.entries)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: Icon(e.value.length > 1 ? Icons.tablet_android : Icons.phone_android),
                  title: Text(e.value.map((d) => fam.childName(d['child_id'] as String?)).join('، ')),
                  subtitle: Text('${e.value.first['device_label'] ?? 'جهاز'} • آخر استخدام: ${timeLabel(e.value.first['last_seen_at'] ?? e.value.first['created_at'])}'),
                  trailing: TextButton(
                    onPressed: () async {
                      if (!await confirmDialog(context, Ar.revoke, 'سيفقد هذا الجهاز الوصول فوراً.', destructive: true)) return;
                      if (!context.mounted) return;
                      await guard(context, () => Api.instance.rpc('revoke_device', {'p_user': e.key}), success: 'تم إلغاء الوصول');
                      reload();
                    },
                    child: const Text(Ar.revoke, style: TextStyle(color: Brand.danger)),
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
              groups.putIfAbsent(cats[a['category_id']] ?? 'أخرى', () => []).add(a);
            }
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Row(children: [
                  const Expanded(child: Text('اختر المهام', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                  Text('${_chosen.length} مختارة'),
                ]),
              ),
              if (acts.isEmpty)
                const Expanded(child: EmptyView(text: 'لا توجد مهام في العائلة بعد. أضفها من شاشة الأنشطة.'))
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
                        subtitle: Text('${g.value.length} مهمة • اختيار الكل'),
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
                      child: Text(_chosen.isEmpty ? 'اختر مهمة واحدة على الأقل' : 'تعيين ${_chosen.length} مهمة'),
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}
