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
import '../../core/reminders.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import '../auth/auth_screens.dart' show PolicySheet;
import 'link_parent.dart';
import 'parent_children.dart' show DevicesScreen;
import 'parent_shell.dart';
import '../../l10n/lang.dart';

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
      appBar: AppBar(title: Text(Ar.navSettings)),
      body: Loader<_SettingsData>(
        key: _key,
        load: _load,
        builder: (context, d, reload) {
          final s = d.settings;
          return ListView(padding: const EdgeInsets.all(16), children: [
            SectionTitle(tr('العائلة', 'Family')),
            Card(child: Column(children: [
              ListTile(
                leading: const Icon(Icons.family_restroom),
                title: Text(Ar.familyName),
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
                title: Text(tr('${Ar.country} و${Ar.timeZone}', '${Ar.country} and ${Ar.timeZone}')),
                subtitle: Text('${countryByCode(d.family['country'] as String?)?.name ?? d.family['country']} • ${d.family['time_zone']}'),
                onTap: () async {
                  var c = (d.family['country'] ?? 'QA') as String;
                  var z = d.family['time_zone'] as String;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dc) => StatefulBuilder(
                      builder: (dc, setS) => AlertDialog(
                        title: Text(Ar.timeZone),
                        content: SizedBox(
                          width: 420,
                          child: CountryTimeZoneFields(country: c, timeZone: z, onChanged: (nc, nz) => setS(() {
                            c = nc;
                            z = nz;
                          })),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(Ar.cancel)),
                          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(Ar.save)),
                        ],
                      ),
                    ),
                  );
                  if (ok != true || !context.mounted) return;
                  await guard(context, () => api.rpc('update_family', {'p_patch': {'country': c, 'time_zone': z}}), success: tr('تم الحفظ', 'Saved'));
                  reload();
                },
              ),
              ListTile(
                leading: const Icon(Icons.phonelink_lock),
                title: Text(Ar.devices),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DevicesScreen())),
              ),
            ])),
            SectionTitle(tr('قواعد النجوم', 'Star rules')),
            Card(child: Column(children: [
              SwitchListTile(
                value: s['five_prayer_bonus_enabled'] as bool,
                onChanged: (v) => _patch({'five_prayer_bonus_enabled': v}),
                title: Text(Ar.fivePrayerBonus),
                subtitle: Text(fmtStars(s['five_prayer_bonus_points'])),
              ),
              ListTile(
                title: Text(tr('قيمة مكافأة الصلوات الخمس', 'Five-prayer bonus value')),
                trailing: Text(fmtNum(s['five_prayer_bonus_points'])),
                onTap: () async {
                  final n = await _askNumber(tr('قيمة مكافأة الصلوات الخمس', 'Five-prayer bonus value'), asInt(s['five_prayer_bonus_points']));
                  if (n != null) _patch({'five_prayer_bonus_points': n});
                },
              ),
              ListTile(
                title: Text(Ar.mosqueMax),
                trailing: Text('${s['mosque_max_per_day']}'),
                onTap: () async {
                  final n = await _askNumber(Ar.mosqueMax, asInt(s['mosque_max_per_day']));
                  if (n != null) _patch({'mosque_max_per_day': n.clamp(0, 5)});
                },
              ),
              ListTile(
                title: Text(Ar.correctionWindow),
                trailing: Text('${s['correction_window_days']}'),
                onTap: () async {
                  final n = await _askNumber(Ar.correctionWindow, asInt(s['correction_window_days']));
                  if (n != null) _patch({'correction_window_days': n.clamp(0, 60)});
                },
              ),
              SwitchListTile(
                value: s['achievements_enabled'] as bool,
                onChanged: (v) => _patch({'achievements_enabled': v}),
                title: Text(Ar.achievementsOn),
              ),
            ])),
            SectionTitle(Ar.schoolDays),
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
            SectionTitle(Ar.holidays, trailing: TextButton.icon(icon: const Icon(Icons.add), label: Text(tr('إضافة', 'Add')), onPressed: _addHoliday)),
            if (d.holidays.isEmpty) Text(tr('أنشطة «أيام الدراسة فقط» تتوقف تلقائياً خلال الإجازات.', '"School days only" activities pause automatically during holidays.')),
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
            SectionTitle(Ar.notificationsTitle),
            Card(child: Column(children: [
              // Delivered by the phone itself at set times (UAT NJM-026); not available in the web app.
              SwitchListTile(value: s['reminders_enabled'] as bool, onChanged: (v) async {
                    await _patch({'reminders_enabled': v});
                    await Reminders.syncParent();
                  },
                  title: Text(tr('تذكير يومي لمراجعة الإنجازات (8 مساءً)', 'Daily reminder to review achievements (8 pm)'))),
              SwitchListTile(value: s['weekly_summary'] as bool, onChanged: (v) async {
                    await _patch({'weekly_summary': v});
                    await Reminders.syncParent();
                  },
                  title: Text(tr('تذكير بملخص الأسبوع (الجمعة 7 مساءً)', 'Weekly summary reminder (Friday 7 pm)'))),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(tr('لا تظهر تفاصيل الأطفال في إشعارات شاشة القفل.', "Children's details never appear in lock-screen notifications.")),
              ),
            ])),
            SectionTitle(Ar.guardians),
            Card(child: Column(children: [
              for (final m in d.members)
                ListTile(
                  leading: Icon(m['role'] == 'owner' ? Icons.verified_user : Icons.person_outline),
                  title: Text((m['display_name'] ?? tr('ولي أمر', 'Parent')) as String),
                  subtitle: Text(m['role'] == 'owner' ? tr('المالك', 'Owner') : tr('ولي أمر مدعو', 'Invited parent')),
                  trailing: fam.isOwner && m['role'] != 'owner'
                      ? IconButton(tooltip: tr('إزالة', 'Remove'), icon: const Icon(Icons.person_remove_outlined), onPressed: () async {
                          if (!await confirmDialog(context, tr('إزالة ولي الأمر', 'Remove parent'), tr('سيفقد هذا الحساب الوصول إلى العائلة.', 'This account will lose access to the family.'), destructive: true)) return;
                          if (!context.mounted) return;
                          await guard(context, () => api.rpc('remove_guardian', {'p_user': m['user_id']}));
                          reload();
                        })
                      : null,
                ),
              if (fam.isOwner)
              ListTile(
                key: const Key('link-parent'),
                leading: Icon(Icons.family_restroom, color: Theme.of(context).colorScheme.primary),
                title: Text(tr('ربط حساب ولي أمر آخر', 'Link a parent account'), style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(tr('أرسل دعوة بالبريد ليتابع الأطفال ويدير نجومهم معك', 'Send an email invitation so they can follow the children and manage their stars with you')),
                trailing: const Icon(Icons.chevron_left),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const LinkParentScreen()));
                  reload();
                },
              ),
              if (fam.isOwner)
                ListTile(
                  leading: const Icon(Icons.pin_outlined),
                  title: Text(tr('دعوة برمز بدلاً من البريد', 'Invite with a code instead of email')),
                  onTap: () async {
                    final code = await guard(context, () => api.rpc<String>('create_guardian_invite'));
                    if (code == null || !context.mounted) return;
                    await showDialog<void>(context: context, builder: (c) => AlertDialog(
                      title: Text(Ar.inviteCode),
                      content: Column(mainAxisSize: MainAxisSize.min, children: [
                        SelectableText(code, textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 4)),
                        const SizedBox(height: 8),
                        Text(tr('صالح لمرة واحدة لمدة 72 ساعة. يُنشئ ولي الأمر الآخر حسابه ثم يختار «لدي رمز دعوة».', 'Valid once for 72 hours. The other parent creates an account, then chooses "I have an invitation code".')),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: code)), child: Text(tr('نسخ', 'Copy'))),
                        FilledButton(onPressed: () => Navigator.pop(c), child: Text(Ar.done)),
                      ],
                    ));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: Text(tr('شارك التطبيق مع عائلة أخرى', 'Share the app with another family')),
                subtitle: Text(tr('رابط عام لا يحتوي على أي بيانات من عائلتك', 'A public link with no data from your family')),
                onTap: () => Share.share(tr('جرّب تطبيق نجومي – كل إنجاز يستاهل نجمة ⭐\nhttps://hussainalhaj.github.io/njoomi/', 'Try the NJOOMI app – every achievement deserves a star ⭐\nhttps://hussainalhaj.github.io/njoomi/')),
              ),
            ])),
            SectionTitle(Ar.theme),
            Card(child: Column(children: [
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(tr('اللغة', 'Language')),
                trailing: const LanguageButton(),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(value: ThemeMode.system, label: Text(tr('تلقائي', 'Automatic'))),
                    ButtonSegment(value: ThemeMode.light, label: Text(tr('فاتح', 'Light'))),
                    ButtonSegment(value: ThemeMode.dark, label: Text(tr('داكن', 'Dark'))),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (v) => ref.read(uiPrefsProvider.notifier).setTheme(v.first),
                ),
              ),
              SwitchListTile(value: prefs.reduceMotion, onChanged: (v) => ref.read(uiPrefsProvider.notifier).setReduceMotion(v),
                  title: Text(Ar.reduceMotion)),
            ])),
            SectionTitle(Ar.privacy),
            Card(child: Column(children: [
              const _BiometricTile(),
              ListTile(leading: const Icon(Icons.policy_outlined), title: Text(tr('سياسة الخصوصية وشروط الاستخدام', 'Privacy Policy and Terms of Use')),
                  onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const PolicySheet())),
              // Only the family's owner may export everyone's data (UAT NJM-037).
              if (fam.isOwner)
                ListTile(leading: const Icon(Icons.download_outlined), title: Text(Ar.exportData), subtitle: Text(tr('ملف JSON', 'JSON file')),
                    onTap: _export),
              ListTile(
                key: const Key('delete-account'),
                leading: const Icon(Icons.delete_forever, color: Brand.danger),
                title: Text(fam.isOwner ? Ar.deleteFamily : tr('حذف حسابي نهائياً', 'Delete my account permanently'), style: const TextStyle(color: Brand.danger)),
                subtitle: Text(fam.isOwner
                    ? tr('يحذف حسابك وبيانات العائلة وكل الصور، ويلغي ربط أجهزة الأطفال', 'Deletes your account, the family\'s data and all photos, and unlinks the children\'s devices')
                    : tr('يحذف حسابك ويزيلك من العائلة. تبقى بيانات العائلة لدى المالك', 'Deletes your account and removes you from the family. The family\'s data stays with the owner')),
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
    final name = await promptText(context, tr('اسم الإجازة', 'Holiday name'), label: tr('مثال: إجازة منتصف العام', 'Example: mid-year break'));
    if (name == null || !mounted) return;
    await guard(context, () => api.rpc('add_holiday', {'p_name': name, 'p_start': isoDate(range.start), 'p_end': isoDate(range.end)}));
    _key.currentState?.reload();
  }

  Future<void> _export() async {
    await guard(context, () async {
      final data = await api.rpc('export_family_data');
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));
      await Share.shareXFiles([XFile.fromData(bytes, name: 'njoomi-family-export-${isoDate(DateTime.now())}.json',
          mimeType: 'application/json')], subject: tr('بيانات عائلة نجومي', 'NJOOMI family data'));
      return true;
    });
  }

  /// Deletes on the server: photos, family data (owner only) and the parent's login, then signs out.
  Future<void> _deleteAccount(bool owner, String familyName) async {
    String confirm = '';
    if (owner) {
      final typed = await promptText(context, Ar.deleteFamily,
          label: tr('سيتم حذف حسابك وكل بيانات العائلة والصور نهائياً ولا يمكن التراجع. اكتب اسم العائلة «$familyName» للتأكيد', 'Your account and all family data and photos will be deleted permanently and this cannot be undone. Type the family name «$familyName» to confirm'));
      if (typed == null || !mounted) return;
      if (typed.trim() != familyName) {
        toast(context, Ar.errors['CONFIRMATION_MISMATCH']!, error: true);
        return;
      }
      confirm = typed.trim();
    } else {
      if (!await confirmDialog(context, tr('حذف حسابي نهائياً', 'Delete my account permanently'),
          tr('سيتم حذف حسابك وإزالتك من العائلة ولا يمكن التراجع. تبقى بيانات الأطفال لدى مالك العائلة.', 'Your account will be deleted and you will be removed from the family; this cannot be undone. The children\'s data stays with the family owner.'),
          ok: tr('حذف حسابي', 'Delete my account'), destructive: true)) return;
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
        title: Text(tr('تم حذف حسابك', 'Your account was deleted')),
        content: Text(tr('حُذف حسابك وبياناتك من نجومي نهائياً. شكراً لاستخدامك التطبيق.', 'Your account and data were permanently deleted from NJOOMI. Thank you for using the app.')),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(Ar.done))],
      ));
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      await ref.read(sessionProvider.notifier).signOut(forget: true);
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
      title: Text(tr('الدخول بالبصمة', 'Biometric sign-in')),
      subtitle: Text(tr('اطلب البصمة أو بصمة الوجه عند فتح التطبيق', 'Ask for fingerprint or face when opening the app')),
      value: on,
      onChanged: (v) async {
        if (v && !await Biometric.authenticate(tr('أكّد هويتك لتفعيل الدخول بالبصمة', 'Confirm it is you to turn on biometric sign-in'))) return;
        await Biometric.setEnabled(uid!, v);
        if (mounted) setState(() => on = v);
      },
    );
  }
}
