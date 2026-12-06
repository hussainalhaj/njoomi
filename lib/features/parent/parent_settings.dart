import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api.dart';
import '../../core/biometric.dart';
import '../../core/countries.dart';
import '../../core/country_picker.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import '../auth/auth_screens.dart' show PolicySheet;
import 'link_parent.dart';
import 'parent_children.dart' show DevicesScreen;
import 'parent_shell.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _key = GlobalKey<LoaderState<_SettingsData>>();
  final api = Api.instance;

  Future<_SettingsData> _load() async {
    final fid = ref.read(familyProvider).familyId;
    // Load in parallel instead of one after another.
    final r = await Future.wait([
      api.select('family_settings', eq: {'family_id': fid}),
      api.select('families', eq: {'id': fid}),
      api.select('family_members', eq: {'family_id': fid}),
      api.select('holidays', order: 'start_date'),
    ]);
    return _SettingsData(r[0].first, r[1].first, r[2], r[3]);
  }

  Future<void> _patch(Map<String, dynamic> p) async {
    await guard(context, () => api.rpc('update_family_settings', {'p_patch': p}));
    _key.currentState?.reload();
  }

  Future<int?> _askNumber(String title, int current) async {
    final v = await promptText(context, title, label: title, initial: '$current', keyboard: TextInputType.number);
    return v == null ? null : int.tryParse(v);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(uiPrefsProvider);
    final fam = ref.watch(familyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(Ar.navSettings)),
      body: Loader<_SettingsData>(
        key: _key,
        load: _load,
        builder: (context, d, reload) {
          final s = d.settings;
          return ListView(padding: const EdgeInsets.all(16), children: [
            const SectionTitle('العائلة'),
            Card(child: Column(children: [
              ListTile(
                leading: const Icon(Icons.family_restroom),
                title: const Text(Ar.familyName),
                subtitle: Text(d.family['name'] as String),
                onTap: () async {
                  final v = await promptText(context, Ar.familyName, label: Ar.familyName, initial: d.family['name'] as String);
                  if (v == null || !context.mounted) return;
                  await guard(context, () => api.rpc('update_family', {'p_patch': {'name': v}}));
                  fam.refresh();
                  reload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('${Ar.country} و${Ar.timeZone}'),
                subtitle: Text('${countryByCode(d.family['country'] as String?)?.name ?? d.family['country']} • ${d.family['time_zone']}'),
                onTap: () async {
                  var c = (d.family['country'] ?? 'QA') as String;
                  var z = d.family['time_zone'] as String;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dc) => StatefulBuilder(
                      builder: (dc, setS) => AlertDialog(
                        title: const Text(Ar.timeZone),
                        content: SizedBox(
                          width: 420,
                          child: CountryTimeZoneFields(country: c, timeZone: z, onChanged: (nc, nz) => setS(() {
                            c = nc;
                            z = nz;
                          })),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text(Ar.cancel)),
                          FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text(Ar.save)),
                        ],
                      ),
                    ),
                  );
                  if (ok != true || !context.mounted) return;
                  await guard(context, () => api.rpc('update_family', {'p_patch': {'country': c, 'time_zone': z}}), success: 'تم الحفظ');
                  reload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.phonelink_lock),
                title: const Text(Ar.devices),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DevicesScreen())),
              ),
            ])),
            const SectionTitle('قواعد النجوم'),
            Card(child: Column(children: [
              SwitchListTile(
                value: s['five_prayer_bonus_enabled'] as bool,
                onChanged: (v) => _patch({'five_prayer_bonus_enabled': v}),
                title: const Text(Ar.fivePrayerBonus),
                subtitle: Text(fmtStars(s['five_prayer_bonus_points'])),
              ),
              ListTile(
                title: const Text('قيمة مكافأة الصلوات الخمس'),
                trailing: Text(fmtNum(s['five_prayer_bonus_points'])),
                onTap: () async {
                  final n = await _askNumber('قيمة مكافأة الصلوات الخمس', asInt(s['five_prayer_bonus_points']));
                  if (n != null) _patch({'five_prayer_bonus_points': n});
                },
              ),
              ListTile(
                title: const Text(Ar.mosqueMax),
                trailing: Text('${s['mosque_max_per_day']}'),
                onTap: () async {
                  final n = await _askNumber(Ar.mosqueMax, asInt(s['mosque_max_per_day']));
                  if (n != null) _patch({'mosque_max_per_day': n.clamp(0, 5)});
                },
              ),
              ListTile(
                title: const Text(Ar.correctionWindow),
                trailing: Text('${s['correction_window_days']}'),
                onTap: () async {
                  final n = await _askNumber(Ar.correctionWindow, asInt(s['correction_window_days']));
                  if (n != null) _patch({'correction_window_days': n.clamp(0, 60)});
                },
              ),
              SwitchListTile(
                value: s['achievements_enabled'] as bool,
                onChanged: (v) => _patch({'achievements_enabled': v}),
                title: const Text(Ar.achievementsOn),
              ),
            ])),
            const SectionTitle(Ar.schoolDays),
            Wrap(spacing: 6, children: [
              for (var i = 0; i < 7; i++)
                FilterChip(
                  label: Text(Ar.weekdays[i]),
                  selected: List<int>.from(s['school_days'] as List).contains(i),
                  onSelected: (v) {
                    final days = List<int>.from(s['school_days'] as List);
                    v ? days.add(i) : days.remove(i);
                    _patch({'school_days': days});
                  },
                ),
            ]),
            SectionTitle(Ar.holidays, trailing: TextButton.icon(icon: const Icon(Icons.add), label: const Text('إضافة'), onPressed: _addHoliday)),
            if (d.holidays.isEmpty) const Text('أنشطة «أيام الدراسة فقط» تتوقف تلقائياً خلال الإجازات.'),
            for (final h in d.holidays)
              ListTile(
                leading: const Icon(Icons.beach_access),
                title: Text(h['name'] as String),
                subtitle: Text('${h['start_date']} → ${h['end_date']}', textDirection: TextDirection.ltr),
                trailing: IconButton(tooltip: Ar.delete, icon: const Icon(Icons.delete_outline), onPressed: () async {
                  await guard(context, () => api.rpc('delete_holiday', {'p_id': h['id']}));
                  reload();
                }),
              ),
            // Phone notifications are not delivered yet, so their switches stay hidden until they work (UAT NJM-026).
            const SectionTitle(Ar.guardians),
            Card(child: Column(children: [
              for (final m in d.members)
                ListTile(
                  leading: Icon(m['role'] == 'owner' ? Icons.verified_user : Icons.person_outline),
                  title: Text((m['display_name'] ?? 'ولي أمر') as String),
                  subtitle: Text(m['role'] == 'owner' ? 'المالك' : 'ولي أمر مدعو'),
                  trailing: fam.isOwner && m['role'] != 'owner'
                      ? IconButton(tooltip: 'إزالة', icon: const Icon(Icons.person_remove_outlined), onPressed: () async {
                          if (!await confirmDialog(context, 'إزالة ولي الأمر', 'سيفقد هذا الحساب الوصول إلى العائلة.', destructive: true)) return;
                          if (!context.mounted) return;
                          await guard(context, () => api.rpc('remove_guardian', {'p_user': m['user_id']}));
                          reload();
                        })
                      : null,
                ),
              ListTile(
                key: const Key('link-parent'),
                leading: Icon(Icons.family_restroom, color: Theme.of(context).colorScheme.primary),
                title: const Text('ربط حساب ولي أمر آخر', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('أرسل دعوة بالبريد ليتابع الأطفال ويدير نجومهم معك'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const LinkParentScreen()));
                  reload();
                },
              ),
              if (fam.isOwner)
                ListTile(
                  leading: const Icon(Icons.pin_outlined),
                  title: const Text('دعوة برمز بدلاً من البريد'),
                  onTap: () async {
                    final code = await guard(context, () => api.rpc<String>('create_guardian_invite'));
                    if (code == null || !context.mounted) return;
                    await showDialog<void>(context: context, builder: (c) => AlertDialog(
                      title: const Text(Ar.inviteCode),
                      content: Column(mainAxisSize: MainAxisSize.min, children: [
                        SelectableText(code, textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 4)),
                        const SizedBox(height: 8),
                        const Text('صالح لمرة واحدة لمدة 72 ساعة. يُنشئ ولي الأمر الآخر حسابه ثم يختار «لدي رمز دعوة».'),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: code)), child: const Text('نسخ')),
                        FilledButton(onPressed: () => Navigator.pop(c), child: const Text(Ar.done)),
                      ],
                    ));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('شارك التطبيق مع عائلة أخرى'),
                subtitle: const Text('رابط عام لا يحتوي على أي بيانات من عائلتك'),
                onTap: () => Share.share('جرّب تطبيق نجومي – كل إنجاز يستاهل نجمة ⭐\nhttps://hussainalhaj.github.io/njoomi/'),
              ),
            ])),
            const SectionTitle(Ar.theme),
            Card(child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('تلقائي')),
                    ButtonSegment(value: ThemeMode.light, label: Text('فاتح')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('داكن')),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (v) => ref.read(uiPrefsProvider.notifier).setTheme(v.first),
                ),
              ),
              SwitchListTile(value: prefs.reduceMotion, onChanged: (v) => ref.read(uiPrefsProvider.notifier).setReduceMotion(v),
                  title: const Text(Ar.reduceMotion)),
            ])),
            const SectionTitle(Ar.privacy),
            Card(child: Column(children: [
              const _BiometricTile(),
              ListTile(leading: const Icon(Icons.policy_outlined), title: const Text('سياسة الخصوصية وشروط الاستخدام'),
                  onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const PolicySheet())),
              ListTile(leading: const Icon(Icons.download_outlined), title: const Text(Ar.exportData), subtitle: const Text('ملف JSON'),
                  onTap: _export),
              ListTile(
                key: const Key('delete-account'),
                leading: const Icon(Icons.delete_forever, color: Brand.danger),
                title: Text(fam.isOwner ? Ar.deleteFamily : 'حذف حسابي نهائياً', style: const TextStyle(color: Brand.danger)),
                subtitle: Text(fam.isOwner
                    ? 'يحذف حسابك وبيانات العائلة وكل الصور، ويلغي ربط أجهزة الأطفال'
                    : 'يحذف حسابك ويزيلك من العائلة. تبقى بيانات العائلة لدى المالك'),
                onTap: () => _deleteAccount(fam.isOwner, d.family['name'] as String),
              ),
            ])),
            const SizedBox(height: 16),
            Text(Ar.pointsNoValue, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text('${Ar.appName} • ${Ar.appNameEn} 1.0.0', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
          ]);
        },
      ),
    );
  }

  Future<void> _addHoliday() async {
    final range = await showDateRangePicker(context: context, firstDate: DateTime.now().subtract(const Duration(days: 30)),
        lastDate: DateTime.now().add(const Duration(days: 400)));
    if (range == null || !mounted) return;
    final name = await promptText(context, 'اسم الإجازة', label: 'مثال: إجازة منتصف العام');
    if (name == null || !mounted) return;
    await guard(context, () => api.rpc('add_holiday', {'p_name': name, 'p_start': isoDate(range.start), 'p_end': isoDate(range.end)}));
    _key.currentState?.reload();
  }

  Future<void> _export() async {
    await guard(context, () async {
      final data = await api.rpc('export_family_data');
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
      await Share.shareXFiles([XFile.fromData(bytes, name: 'njoomi-family-export-${isoDate(DateTime.now())}.json',
          mimeType: 'application/json')], subject: 'بيانات عائلة نجومي');
      return true;
    });
  }

  /// Deletes on the server: photos, family data (owner only) and the parent's login, then signs out.
  Future<void> _deleteAccount(bool owner, String familyName) async {
    String confirm = '';
    if (owner) {
      final typed = await promptText(context, Ar.deleteFamily,
          label: 'سيتم حذف حسابك وكل بيانات العائلة والصور نهائياً ولا يمكن التراجع. اكتب اسم العائلة «$familyName» للتأكيد');
      if (typed == null || !mounted) return;
      if (typed.trim() != familyName) {
        toast(context, Ar.errors['CONFIRMATION_MISMATCH']!, error: true);
        return;
      }
      confirm = typed.trim();
    } else {
      if (!await confirmDialog(context, 'حذف حسابي نهائياً',
          'سيتم حذف حسابك وإزالتك من العائلة ولا يمكن التراجع. تبقى بيانات الأطفال لدى مالك العائلة.',
          ok: 'حذف حسابي', destructive: true)) return;
      if (!mounted) return;
    }
    final ok = await guard(context, () async {
      final res = await Supabase.instance.client.functions.invoke('delete-account', body: {'confirm_name': confirm});
      final r = Map<String, dynamic>.from(res.data as Map);
      if (r['ok'] != true) throw AppException((r['error'] ?? 'FAILED') as String);
      return true;
    });
    if (ok == true && mounted) {
      await showDialog<void>(context: context, builder: (c) => AlertDialog(
        icon: const Icon(Icons.check_circle_outline, size: 40),
        title: const Text('تم حذف حسابك'),
        content: const Text('حُذف حسابك وبياناتك من نجومي نهائياً. شكراً لاستخدامك التطبيق.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text(Ar.done))],
      ));
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      await ref.read(sessionProvider.notifier).signOut();
    }
  }
}

class _SettingsData {
  _SettingsData(this.settings, this.family, this.members, this.holidays);
  final Map<String, dynamic> settings, family;
  final List<Map<String, dynamic>> members, holidays;
}

class _BiometricTile extends ConsumerStatefulWidget {
  const _BiometricTile();
  @override
  ConsumerState<_BiometricTile> createState() => _BiometricTileState();
}

class _BiometricTileState extends ConsumerState<_BiometricTile> {
  bool? available;
  bool on = false;

  String? get uid => ref.read(sessionProvider.notifier).userId;

  @override
  void initState() {
    super.initState();
    () async {
      final av = await Biometric.available();
      final en = uid == null ? false : await Biometric.enabled(uid!);
      if (mounted) setState(() {
        available = av;
        on = en;
      });
    }();
  }

  @override
  Widget build(BuildContext context) {
    if (available != true || uid == null) return const SizedBox.shrink();
    return SwitchListTile(
      secondary: const Icon(Icons.fingerprint),
      title: const Text('الدخول بالبصمة'),
      subtitle: const Text('اطلب البصمة أو بصمة الوجه عند فتح التطبيق'),
      value: on,
      onChanged: (v) async {
        if (v && !await Biometric.authenticate('أكّد هويتك لتفعيل الدخول بالبصمة')) return;
        await Biometric.setEnabled(uid!, v);
        if (mounted) setState(() => on = v);
      },
    );
  }
}
