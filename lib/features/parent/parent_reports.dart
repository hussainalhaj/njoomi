import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'parent_shell.dart';
import 'premium_screen.dart';
import '../../core/plan.dart';
import '../../l10n/lang.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  // Weekly and monthly reports are Premium; the Free plan sees today's report.
  late int range = ref.read(planProvider).premium ? 7 : 1;
  String? child;
  final _key = GlobalKey<LoaderState<Map<String, dynamic>>>();

  (String, String) _dates() {
    final to = DateTime.parse(ref.read(familyProvider).today);
    final from = range == 0 ? DateTime(to.year, to.month, 1) : to.subtract(Duration(days: range - 1));
    return (isoDate(from), isoDate(to));
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    return Scaffold(
      appBar: AppBar(title: Text(Ar.navReports), actions: [
        IconButton(tooltip: Ar.exportCsv, icon: const Icon(Icons.file_download_outlined), onPressed: _exportCsv),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (v, l) in [(1, Ar.today), (7, tr('أسبوع', 'Week')), (30, tr('30 يوماً', '30 days')), (0, tr('هذا الشهر', 'This month'))])
              ChoiceChip(
                  avatar: v != 1 && !ref.watch(planProvider).premium ? const Icon(Icons.lock_outline, size: 16) : null,
                  label: Text(l), selected: range == v, onSelected: (_) {
                if (v != 1 && !ref.read(planProvider).premium) {
                  showPremium(context, reason: tr('التقارير الأسبوعية والشهرية ضمن بريميوم.', 'Weekly and monthly reports are part of Premium.'));
                  return;
                }
                setState(() => range = v);
                _key.currentState?.reload();
              }),
            DropdownButton<String?>(
              value: child,
              hint: Text(tr('كل الأبناء', 'All children')),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(tr('كل الأبناء', 'All children'))),
                for (final c in fam.children) DropdownMenuItem<String?>(value: c['id'] as String, child: Text(c['name'] as String)),
              ],
              onChanged: (v) {
                setState(() => child = v);
                _key.currentState?.reload();
              },
            ),
          ]),
        ),
        Expanded(
          child: Loader<Map<String, dynamic>>(
            key: _key,
            load: () {
              final (f, t) = _dates();
              return Api.instance.rpc<Map<String, dynamic>>('family_report', {'p_from': f, 'p_to': t, 'p_child': child});
            },
            builder: (context, r, reload) => _body(context, fam, r),
          ),
        ),
      ]),
    );
  }

  List<Map<String, dynamic>> _list(dynamic v) =>
      List<Map<String, dynamic>>.from(((v ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));

  Widget _body(BuildContext context, FamilyData fam, Map<String, dynamic> r) {
    final byChild = _list(r['by_child']);
    final daily = _list(r['daily']);
    final cats = _list(r['by_category']);
    final top = _list(r['top_activities']);
    final reds = _list(r['redemptions']);
    final maxDaily = daily.fold<int>(1, (m, d) => asInt(d['points']) > m ? asInt(d['points']) : m);
    final maxCat = cats.fold<int>(1, (m, d) => asInt(d['points']) > m ? asInt(d['points']) : m);
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final c in byChild)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c['name'] as String, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Builder(builder: (_) {
                final sched = asInt(c['scheduled']);
                final pct = sched == 0 ? null : (asInt(c['completed_scheduled']) / sched * 100).clamp(0, 100).round();
                return Wrap(spacing: 16, runSpacing: 6, children: [
                  _kv(tr('مكتسبة', 'Earned'), fmtNum(c['earned'])),
                  _kv(tr('مستبدلة', 'Redeemed'), fmtNum(c['redeemed'])),
                  _kv(tr('معتمدة', 'Approved'), '${c['approved']}'),
                  _kv(tr('معلقة', 'Pending'), '${c['pending']}'),
                  _kv(tr('معذور / غير مطلوب', 'Excused / not required'), '${c['excused']}'),
                  _kv(tr('نسبة الإنجاز', 'Completion rate'), pct == null ? '—' : '$pct%'),
                ]);
              }),
            ]),
          ),
        ),
      Text(tr('تُحسب نسبة الإنجاز من الأنشطة اليومية المجدولة فقط، ولا تدخل فيها الأيام المعذورة أو الموقوفة أو الإجازات.', 'The completion rate counts scheduled daily activities only; excused, paused and holiday days are not included.'),
          style: TextStyle(fontSize: 12)),
      if (daily.length > 1) ...[
        SectionTitle(tr('النجوم المكتسبة يومياً', 'Stars earned per day')),
        Semantics(
          label: tr('رسم بياني للنجوم اليومية', 'Chart of daily stars'),
          child: SizedBox(
            height: 160,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final d in daily)
                Expanded(
                  child: Tooltip(
                    message: '${d['day']}: ${fmtStars(d['points'])}',
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Container(
                        height: 130 * asInt(d['points']) / maxDaily,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(color: Brand.emerald, borderRadius: BorderRadius.circular(4)),
                      ),
                      if (daily.length <= 10)
                        Text('${DateTime.parse(d['day'] as String).day}', style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ],
      if (cats.isNotEmpty) ...[
        SectionTitle(tr('النجوم حسب الفئة', 'Stars by category')),
        for (final c in cats)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(width: 120, child: Text(c['name'] as String)),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: asInt(c['points']) / maxCat, minHeight: 14,
                      color: Brand.goldDeep, backgroundColor: Brand.gold.withValues(alpha: 0.2)),
                ),
              ),
              SizedBox(width: 60, child: Text(fmtNum(c['points']), textAlign: TextAlign.end)),
            ]),
          ),
      ],
      if (top.isNotEmpty) ...[
        SectionTitle(tr('أكثر الأنشطة إنجازاً', 'Most completed activities')),
        for (final t in top)
          ListTile(dense: true, leading: Icon(iconFor(t['icon'] as String?)), title: Text(t['name'] as String), trailing: Text('${t['approved']}')),
      ],
      if (reds.isNotEmpty) ...[
        SectionTitle(tr('سجل المكافآت', 'Reward history')),
        for (final x in reds)
          ListTile(
            dense: true,
            title: Text('${fam.childName(x['child_id'] as String?)} – ${x['reward_name']}'),
            subtitle: Text('${redemptionStatus(x['status'] as String)} • ${timeLabel(x['requested_at'])}'),
            trailing: Text(fmtNum(x['cost'])),
          ),
      ],
    ]);
  }

  Widget _kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        Text(k, style: const TextStyle(fontSize: 12)),
      ]);

  /// UTF-8 CSV (with BOM so Excel shows Arabic correctly) of ledger + completions.
  Future<void> _exportCsv() async {
    final fam = ref.read(familyProvider);
    final (f, t) = _dates();
    await guard(context, () async {
      final api = Api.instance;
      final tx = await api.select('points_transactions', order: 'created_at', ascending: true, limit: 5000);
      final subs = await api.select('activity_submissions', columns: 'child_id,local_date,status,points_snapshot,activities(name)',
          order: 'local_date', ascending: true, limit: 5000);
      String esc(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
      final b = StringBuffer('﻿');
      b.writeln([tr('القسم', 'Section'), tr('التاريخ', 'Date'), tr('الطفل', 'Child'), tr('النوع / الحالة', 'Type / status'), tr('الوصف', 'Description'), tr('النجوم', 'Stars')].map(esc).join(','));
      for (final x in tx) {
        final d = (x['local_date'] ?? (x['created_at'] as String).substring(0, 10)) as String;
        if (d.compareTo(f) < 0 || d.compareTo(t) > 0) continue;
        if (child != null && x['child_id'] != child) continue;
        b.writeln([ tr('سجل النجوم', 'Star history'), d, fam.childName(x['child_id'] as String?), Ar.txTypes[x['type']] ?? x['type'], x['description'], x['amount']]
            .map(esc).join(','));
      }
      for (final s in subs) {
        final d = s['local_date'] as String;
        if (d.compareTo(f) < 0 || d.compareTo(t) > 0) continue;
        if (child != null && s['child_id'] != child) continue;
        b.writeln([tr('الأنشطة', 'Activities'), d, fam.childName(s['child_id'] as String?), s['status'], (s['activities'] as Map?)?['name'], s['points_snapshot']]
            .map(esc).join(','));
      }
      // In memory, so it works the same on phones and in the web app.
      final bytes = Uint8List.fromList(utf8.encode(b.toString()));
      await Share.shareXFiles([XFile.fromData(bytes, name: 'njoomi-report-$f-$t.csv', mimeType: 'text/csv')],
          subject: tr('تقرير نجومي', 'NJOOMI report'));
      return true;
    });
  }
}
