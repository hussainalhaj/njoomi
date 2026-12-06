import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/offline.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'child_rewards.dart' show CategoryHeader;
import 'child_shell.dart';
import '../../l10n/lang.dart';

/// available | pending | done | review | excused | not_required
String activityStatus(Map<String, dynamic> a, {bool queued = false}) {
  if (a['day_status'] != null) return a['day_status'] as String;
  if (queued) return 'offline';
  final approved = asInt(a['approved']), pending = asInt(a['pending']), max = asInt(a['max_per_period']);
  if (approved >= max) return 'done';
  if (approved + pending >= max) return 'pending';
  if (a['last_review_note'] != null && pending == 0) return 'review';
  if (pending > 0) return 'pending';
  return 'available';
}

String statusLabel(String s) => switch (s) {
      'pending' => Ar.stPending,
      'done' => Ar.stDone,
      'review' => Ar.stReview,
      'excused' => Ar.stExcused,
      'not_required' => Ar.stNotRequired,
      'offline' => Ar.waitingConnection,
      _ => Ar.stAvailable,
    };

class ChildTasks extends StatefulWidget {
  const ChildTasks({super.key, required this.data});
  final ChildData data;
  @override
  State<ChildTasks> createState() => _ChildTasksState();
}

class _ChildTasksState extends State<ChildTasks> {
  /// The open category once the child has tapped one (null = all closed). Before any tap, the first is open.
  String? _open;
  bool _touched = false;
  ChildData get data => widget.data;

  @override
  Widget build(BuildContext context) {
    if (data.loading) return const LoadingView();
    if (data.day == null) return ErrorView(data.error ?? 'unknown', onRetry: data.refresh);
    final acts = List<Map<String, dynamic>>.from(((data.day!['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
    if (acts.isEmpty) {
      return RefreshIndicator(
          onRefresh: data.refresh,
          child: ListView(children: [SizedBox(height: 120), EmptyView(text: tr('لا توجد مهام لهذا اليوم. استمتع بيومك!', 'No tasks today. Enjoy your day!'))]));
    }
    // "When it happens" activities (an exam, a new surah…) live in their own folded section.
    final events = acts.where((a) => a['period'] == 'event').toList();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final a in acts.where((a) => a['period'] != 'event')) {
      groups.putIfAbsent(a['category_name'] as String? ?? '', () => []).add(a);
    }
    final early = data.uiMode == 'early';
    return RefreshIndicator(
      onRefresh: data.refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(Ar.navTasks, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        ),
        for (final e in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CategoryHeader(
              title: e.key.isEmpty ? tr('مهامي', 'My tasks') : e.key,
              subtitle: () {
                final done = e.value.where((a) => activityStatus(a, queued: _isQueued(data, a)) == 'done').length;
                return done == e.value.length ? tr('أنجزت الكل 🎉 (${e.value.length})', 'All done 🎉 (${e.value.length})') : tr('أنجزت $done من ${e.value.length}', 'Done $done of ${e.value.length}');
              }(),
              open: (_touched ? _open : groups.keys.first) == e.key,
              onTap: () => setState(() {
                final wasOpen = (_touched ? _open : groups.keys.first) == e.key;
                _touched = true;
                _open = wasOpen ? null : e.key;
              }),
            ),
          ),
          if ((_touched ? _open : groups.keys.first) != e.key)
            const SizedBox.shrink()
          else if (early)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [for (final a in e.value) _EarlyCard(a: a, data: data)],
            )
          else
            for (final a in e.value)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: ActivityCard(a: a, data: data)),
          if (early) const SizedBox(height: 12),
        ],
        if (events.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 8),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: const Icon(Icons.emoji_events, color: Brand.goldDeep),
              title: Text('${Ar.specialMoments} (${events.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(Ar.specialMomentsHint),
              childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final a in events)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: ActivityCard(a: a, data: data)),
              ],
            ),
          ),
      ]),
    );
  }
}

bool _isQueued(ChildData d, Map<String, dynamic> a) =>
    d.queued.any((q) => q.activityId == a['id'] && q.localDate == d.today);

class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.a, required this.data});
  final Map<String, dynamic> a;
  final ChildData data;

  @override
  Widget build(BuildContext context) {
    final st = activityStatus(a, queued: _isQueued(data, a));
    final canDo = st == 'available' || st == 'review';
    final max = asInt(a['max_per_period']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            width: 52, height: 52,
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16)),
            child: Icon(iconFor(a['icon'] as String?), color: Theme.of(context).colorScheme.primary, size: 28),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a['name'] as String, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StarCount(asInt(a['points']), size: 14),
                StatusChip(st),
                if (max > 1) Text('${asInt(a['approved'])}/$max', style: Theme.of(context).textTheme.bodySmall),
                if (a['frequency_label'] != null)
                  Text('• ${a['frequency_label']}', style: Theme.of(context).textTheme.bodySmall),
                if (a['parent_assisted'] == true)
                  Text('• ${Ar.parentAssisted}', style: TextStyle(fontSize: 12, color: Brand.goldDeep)),
              ]),
              if (st == 'review' && a['last_review_note'] != null)
                Padding(padding: const EdgeInsets.only(top: 4),
                    child: Text('${a['last_review_note']}', style: const TextStyle(color: Brand.danger))),
              if (a['description'] != null && (a['description'] as String).isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4),
                    child: Text(a['description'] as String, style: Theme.of(context).textTheme.bodySmall)),
            ]),
          ),
          const SizedBox(width: 8),
          if (canDo)
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(56, 48), padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => openSubmit(context, data, a),
              child: Text(Ar.markDone),
            )
          else if (st == 'done')
            Icon(Icons.check_circle, color: Brand.success, size: 34, semanticLabel: Ar.stDone),
        ]),
      ),
    );
  }
}

class _EarlyCard extends StatelessWidget {
  const _EarlyCard({required this.a, required this.data});
  final Map<String, dynamic> a;
  final ChildData data;
  @override
  Widget build(BuildContext context) {
    final st = activityStatus(a, queued: _isQueued(data, a));
    final canDo = st == 'available' || st == 'review';
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: canDo ? () => openSubmit(context, data, a) : null,
        child: Semantics(
          button: canDo,
          label: tr('${a['name']}، ${statusLabel(st)}، ${fmtStars(a['points'])}', '${a['name']}, ${statusLabel(st)}, ${fmtStars(a['points'])}'),
          excludeSemantics: true,
          child: Stack(children: [
            Center(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(iconFor(a['icon'] as String?), size: 56, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 6),
                Text(a['name'] as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                StarCount(asInt(a['points']), size: 16),
              ]),
            ),
            if (st != 'available')
              PositionedDirectional(top: 8, end: 8, child: Icon(
                  st == 'done' ? Icons.check_circle : st == 'pending' ? Icons.hourglass_top : Icons.remove_circle_outline,
                  color: st == 'done' ? Brand.success : Brand.warning, size: 30)),
          ]),
        ),
      ),
    );
  }
}

Future<void> openSubmit(BuildContext context, ChildData data, Map<String, dynamic> a) async {
  final details = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SubmitSheet(a: a, data: data),
  );
  if (details == null || !context.mounted) return;
  final idem = newIdempotencyKey();
  try {
    final r = Map<String, dynamic>.from(await Api.instance.rpc('submit_activity', {
      'p_child': data.childId, 'p_activity': a['id'], 'p_idem': idem, 'p_local_date': null, 'p_details': details,
    }));
    if (!context.mounted) return;
    if (r['status'] == 'approved') {
      await celebrate(context, asInt(r['points']));
    } else {
      toast(context, Ar.sentForApproval);
    }
  } on AppException catch (e) {
    if (e.isNetwork) {
      // Prepare offline; the server will validate date, limits and duplicates on sync.
      await OfflineQueue.add(QueuedSubmission(
          idem: idem, childId: data.childId, activityId: a['id'] as String,
          localDate: data.today, details: details, activityName: a['name'] as String));
      if (context.mounted) toast(context, Ar.waitingConnection);
    } else if (context.mounted) {
      toast(context, e.message, error: true);
    }
  }
  await data.refresh(sync: false);
}

Future<void> celebrate(BuildContext context, int points) async {
  HapticFeedback.mediumImpact();
  final reduce = MediaQuery.of(context).disableAnimations;
  await showDialog<void>(
    context: context,
    builder: (c) => Dialog(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: reduce ? 1 : 0.4, end: 1),
            duration: Duration(milliseconds: reduce ? 0 : 600),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: const Icon(Icons.star_rounded, color: Brand.gold, size: 110),
          ),
          Text(Ar.earned(points), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('رائع!', 'Great!'))),
        ]),
      ),
    ),
  );
}

/// Collects the details needed for an activity type (timer, pages, prayer...).
class SubmitSheet extends StatefulWidget {
  const SubmitSheet({super.key, required this.a, required this.data});
  final Map<String, dynamic> a;
  final ChildData data;
  @override
  State<SubmitSheet> createState() => _SubmitSheetState();
}

class _SubmitSheetState extends State<SubmitSheet> {
  final _book = TextEditingController();
  final _pages = TextEditingController();
  final _minutes = TextEditingController();
  final _qty = TextEditingController();
  final _notes = TextEditingController();
  String? _prayer;
  Timer? _timer;
  int _seconds = 0;
  bool _running = false;

  Map<String, dynamic> get a => widget.a;
  bool get isDuration => a['kind'] == 'duration' || a['target_unit'] == 'minutes';
  bool get isReading => a['category_key'] == 'reading';
  bool get isMosque => a['is_mosque_bonus'] == true;
  bool get isQuantity => a['kind'] == 'quantity';

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (_running) {
      _timer?.cancel();
    } else {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {
            _seconds++;
            _minutes.text = '${_seconds ~/ 60}';
          }));
    }
    setState(() => _running = !_running);
  }

  @override
  Widget build(BuildContext context) {
    final acts = List<Map<String, dynamic>>.from(((widget.data.day?['activities'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
    final prayers = acts.where((p) => p['prayer_key'] != null).toList();
    final usedMosque = List<String>.from((a['mosque_prayers'] ?? []) as List);
    final target = a['target_value'];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(iconFor(a['icon'] as String?), size: 36, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(child: Text(a['name'] as String, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
            StarCount(asInt(a['points'])),
          ]),
          if (target != null && isDuration)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('الهدف: $target ${Ar.minutes}', 'Goal: $target ${Ar.minutes}'))),
          const SizedBox(height: 16),
          if (isMosque) ...[
            Text(Ar.whichPrayer, style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in prayers)
                ChoiceChip(
                  label: Text(p['name'] as String),
                  selected: _prayer == p['id'],
                  onSelected: usedMosque.contains(p['id']) ? null : (_) => setState(() => _prayer = p['id'] as String),
                ),
            ]),
            const SizedBox(height: 16),
          ],
          if (isDuration) ...[
            Center(
              child: Text(
                '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _toggle,
                  icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                  label: Text(_running ? Ar.pause : (_seconds == 0 ? Ar.startTimer : Ar.resume)),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _minutes, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: Ar.readingTime)),
            const SizedBox(height: 12),
          ],
          if (isReading) ...[
            TextField(controller: _book, decoration: InputDecoration(labelText: '${Ar.bookName} (${Ar.optional})')),
            const SizedBox(height: 12),
            TextField(controller: _pages, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(labelText: '${Ar.pageCount} (${Ar.optional})')),
            const SizedBox(height: 12),
          ],
          if (isQuantity) ...[
            TextField(controller: _qty, keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: Ar.quantity, helperText: target == null ? null : tr('الهدف: $target', 'Goal: $target'))),
            const SizedBox(height: 12),
          ],
          if (widget.data.uiMode != 'early')
            TextField(controller: _notes, maxLength: 300,
                decoration: InputDecoration(labelText: '${Ar.notes} (${Ar.optional})')),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(Ar.markDone),
            onPressed: isMosque && _prayer == null
                ? null
                : () {
                    _timer?.cancel();
                    final d = <String, dynamic>{};
                    if (_prayer != null) d['prayer_activity_id'] = _prayer;
                    if (_minutes.text.isNotEmpty) d['duration_minutes'] = int.parse(_minutes.text);
                    if (_pages.text.isNotEmpty) d['pages'] = int.parse(_pages.text);
                    if (_book.text.trim().isNotEmpty) d['book_title'] = _book.text.trim();
                    if (_qty.text.isNotEmpty) d['quantity'] = num.tryParse(_qty.text);
                    if (_notes.text.trim().isNotEmpty) d['notes'] = _notes.text.trim();
                    Navigator.pop(context, d);
                  },
          ),
        ]),
      ),
    );
  }
}
