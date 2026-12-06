import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'parent_shell.dart';
import '../../l10n/lang.dart';

/// Approval centre: activity completions (bulk) and reward requests.
class ApprovalsScreen extends ConsumerStatefulWidget {
  const ApprovalsScreen({super.key, this.standalone = false});
  final bool standalone;
  @override
  ConsumerState<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends ConsumerState<ApprovalsScreen> {
  final selected = <String>{};
  final _loaderKey = GlobalKey<LoaderState<_ApprovalData>>();
  bool busy = false;

  Future<_ApprovalData> _load() async {
    final api = Api.instance;
    final subs = await api.select('activity_submissions',
        columns: 'id,child_id,activity_id,local_date,submitted_at,points_snapshot,duration_minutes,pages,book_title,notes,quantity,source,'
            'activities(name,icon)',
        eq: {'status': 'pending'}, order: 'submitted_at', ascending: true, limit: 300);
    final reds = await api.select('reward_redemptions', inColumn: 'status', inValues: ['pending', 'approved'],
        order: 'requested_at', ascending: true, limit: 200);
    return _ApprovalData(subs, reds);
  }

  Future<void> _reload() async {
    selected.clear();
    await _loaderKey.currentState?.reload();
    ref.read(familyProvider).refresh();
  }

  Future<void> _act(Future<void> Function() f, String ok) async {
    setState(() => busy = true);
    await guard(context, () async {
      await f();
      return true;
    }, success: ok);
    if (!mounted) return;
    setState(() => busy = false);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final fam = ref.watch(familyProvider);
    final body = DefaultTabController(
      length: 2,
      child: Column(children: [
        TabBar(tabs: [Tab(text: tr('إنجاز الأنشطة', 'Activity completions')), Tab(text: tr('طلبات المكافآت', 'Reward requests'))]),
        Expanded(
          child: Loader<_ApprovalData>(
            key: _loaderKey,
            load: _load,
            builder: (context, d, reload) => TabBarView(children: [
              _submissions(context, fam, d.subs),
              _redemptions(context, fam, d.reds),
            ]),
          ),
        ),
      ]),
    );
    if (!widget.standalone) return body;
    return Scaffold(appBar: AppBar(title: Text(Ar.navApprovals)), body: body);
  }

  Widget _submissions(BuildContext context, FamilyData fam, List<Map<String, dynamic>> subs) {
    if (subs.isEmpty) {
      return RefreshIndicator(onRefresh: _reload,
          child: ListView(children: [SizedBox(height: 100), EmptyView(text: tr('لا توجد طلبات بانتظار الموافقة', 'No requests waiting for approval'), icon: Icons.done_all)]));
    }
    final allSelected = selected.length == subs.length;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          Checkbox(
            value: allSelected,
            onChanged: (v) => setState(() {
              selected.clear();
              if (v == true) selected.addAll(subs.map((s) => s['id'] as String));
            }),
          ),
          Text(tr('تحديد الكل', 'Select all')),
          const Spacer(),
          Text(tr('${selected.length} محدد', '${selected.length} selected')),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            itemCount: subs.length,
            itemBuilder: (c, i) {
              final s = subs[i];
              final act = Map<String, dynamic>.from((s['activities'] ?? {}) as Map);
              final extra = [
                if (s['duration_minutes'] != null) '${s['duration_minutes']} ${Ar.minutes}',
                if (s['pages'] != null) tr('${s['pages']} صفحة', '${s['pages']} pages'),
                if (s['book_title'] != null) '«${s['book_title']}»',
                if (s['quantity'] != null) '${Ar.quantity}: ${s['quantity']}',
                if (s['source'] == 'offline') tr('أُرسل بدون اتصال', 'Sent offline'),
              ].join(' • ');
              return Card(
                margin: const EdgeInsets.only(top: 8),
                child: CheckboxListTile(
                  value: selected.contains(s['id']),
                  onChanged: (v) => setState(() => v! ? selected.add(s['id'] as String) : selected.remove(s['id'])),
                  secondary: Icon(iconFor(act['icon'] as String?), color: Theme.of(context).colorScheme.primary),
                  title: Text('${fam.childName(s['child_id'] as String?)} – ${act['name'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([
                    '${dayLabel(s['local_date'] as String?, today: fam.today)} • ${fmtStars(s['points_snapshot'])}',
                    if (extra.isNotEmpty) extra,
                    if (s['notes'] != null) '${Ar.notes}: ${s['notes']}',
                  ].join('\n')),
                ),
              );
            },
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                icon: const Icon(Icons.done_all),
                label: Text('${Ar.approve} (${selected.length})'),
                onPressed: selected.isEmpty || busy
                    ? null
                    : () => _act(() => Api.instance.rpc('approve_submissions', {'p_ids': selected.toList()}), tr('تمت الموافقة', 'Approved')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: selected.isEmpty || busy
                    ? null
                    : () async {
                        final note = await promptText(context, Ar.returnForReview, label: tr('ملاحظة للطفل', 'Note for the child'), requiredField: false);
                        if (note == null) return;
                        await _act(() => Api.instance.rpc('review_submissions',
                            {'p_ids': selected.toList(), 'p_action': 'return', 'p_note': note.isEmpty ? null : note}), tr('أُعيد للمراجعة', 'Sent back for review'));
                      },
                child: Text(tr('مراجعة', 'Review')),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _redemptions(BuildContext context, FamilyData fam, List<Map<String, dynamic>> reds) {
    if (reds.isEmpty) {
      return RefreshIndicator(onRefresh: _reload,
          child: ListView(children: [SizedBox(height: 100), EmptyView(text: tr('لا توجد طلبات مكافآت', 'No reward requests'), icon: Icons.redeem)]));
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        for (final r in reds)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.card_giftcard, color: Brand.goldDeep),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${fam.childName(r['child_id'] as String?)} – ${r['reward_name']}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                  StarCount(asInt(r['cost']), size: 15),
                ]),
                const SizedBox(height: 4),
                Text('${redemptionStatus(r['status'] as String)} • ${timeLabel(r['requested_at'])}'),
                const SizedBox(height: 8),
                if (r['status'] == 'pending')
                  Row(children: [
                    Expanded(child: FilledButton(onPressed: busy ? null : () => _act(
                        () => Api.instance.rpc('decide_redemption', {'p_id': r['id'], 'p_approve': true, 'p_note': null}),
                        tr('تمت الموافقة', 'Approved')), child: Text(Ar.approve))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: busy ? null : () async {
                      final note = await promptText(context, Ar.reject, label: tr('ملاحظة للطفل (اختياري)', 'Note for the child (optional)'), requiredField: false);
                      if (note == null) return;
                      await _act(() => Api.instance.rpc('decide_redemption',
                          {'p_id': r['id'], 'p_approve': false, 'p_note': note.isEmpty ? null : note}), tr('أُعيدت النجوم', 'Stars returned'));
                    }, child: Text(Ar.reject))),
                  ])
                else
                  Row(children: [
                    Expanded(child: FilledButton.icon(icon: const Icon(Icons.check), onPressed: busy ? null : () => _act(
                        () => Api.instance.rpc('confirm_delivery', {'p_id': r['id']}), tr('تم التسليم', 'Delivered')),
                        label: Text(Ar.confirmDelivery))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: busy ? null : () async {
                      final reason = await promptText(context, Ar.refund);
                      if (reason == null) return;
                      await _act(() => Api.instance.rpc('refund_redemption', {'p_id': r['id'], 'p_reason': reason}), tr('أُعيدت النجوم', 'Stars returned'));
                    }, child: Text(Ar.refund))),
                  ]),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _ApprovalData {
  _ApprovalData(this.subs, this.reds);
  final List<Map<String, dynamic>> subs, reds;
}
