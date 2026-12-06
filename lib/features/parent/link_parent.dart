import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import '../../l10n/lang.dart';

/// "Link a Parent Account": invite the other parent by email so both manage the same children.
class LinkParentScreen extends StatefulWidget {
  const LinkParentScreen({super.key});
  @override
  State<LinkParentScreen> createState() => _LinkParentScreenState();
}

class _LinkParentScreenState extends State<LinkParentScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  List<Map<String, dynamic>> _pending = [];

  static final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static Map<String, String> get _errors => {
    'INVALID_EMAIL': tr('أدخل بريداً إلكترونياً صحيحاً', 'Enter a valid email address'),
    'SELF_INVITE': tr('هذا بريدك أنت. أدخل بريد ولي الأمر الآخر.', 'This is your own email. Enter the other parent\'s email.'),
    'ALREADY_MEMBER': tr('هذا الحساب مرتبط بعائلتك بالفعل.', 'This account is already linked to your family.'),
    'RATE_LIMITED': tr('أرسلت دعوات كثيرة اليوم. حاول لاحقاً.', 'You sent many invitations today. Try again later.'),
    'FORBIDDEN': tr('لا تملك صلاحية دعوة ولي أمر.', 'You are not allowed to invite a parent.'),
  };

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  Future<void> _loadPending() async {
    try {
      final r = await Supabase.instance.client.rpc('list_parent_invites');
      if (mounted) setState(() => _pending = List<Map<String, dynamic>>.from(r as List));
    } catch (_) {/* the list is a convenience; ignore failures */}
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await _send(_email.text.trim().toLowerCase());
  }

  /// Sends (or re-sends) the invitation email; a re-send replaces the older link and restarts the 7 days.
  Future<void> _send(String email) async {
    setState(() => _busy = true);
    Map<String, dynamic>? r;
    try {
      final res = await Supabase.instance.client.functions.invoke('invite-parent', body: {'email': email});
      r = Map<String, dynamic>.from(res.data as Map);
    } catch (e) {
      if (mounted) toast(context, mapError(e).message, error: true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (r == null) return;
    if (r['ok'] != true) {
      toast(context, _errors[r['error']] ?? Ar.errors['network']!, error: true);
      return;
    }
    final sent = r['sent'] != 'none';
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (c) => AlertDialog(
        icon: Icon(sent ? Icons.mark_email_read_outlined : Icons.info_outline, size: 40),
        title: Text(sent ? tr('تم إرسال الدعوة', 'Invitation sent') : tr('تم حفظ الدعوة', 'Invitation saved')),
        content: Text(sent
            ? tr('أرسلنا دعوة إلى\n$email\n\nاطلب من ولي الأمر الآخر فتح بريده والضغط على رابط الدعوة. '
                'سيفتح الرابط تطبيق نجومي ويطلب منه إنشاء كلمة مرور، ثم يختار «قبول الانضمام» ليرى أطفالكما ونجومهم معك.\n\n'
                'الدعوة صالحة لمدة 7 أيام. إن لم يجد الرسالة فليتحقق من مجلد الرسائل غير المرغوب فيها.', 'We sent an invitation to\n$email\n\nAsk the other parent to open their email and tap the invitation link. The link opens NJOOMI and asks them to create a password, then they tap Accept and join to see your children and their stars with you.\n\nThe invitation is valid for 7 days. If they cannot find the email, they should check their spam folder.')
            : tr('حفظنا الدعوة لـ\n$email\nلكن تعذّر إرسال البريد الآن.\n\n'
                'اطلب من ولي الأمر الآخر تنزيل نجومي وإنشاء حساب بهذا البريد نفسه، '
                'وسيرتبط بعائلتك تلقائياً عند أول دخول (خلال 7 أيام).', 'We saved the invitation for\n$email\nbut could not send the email right now.\n\nAsk the other parent to download NJOOMI and create an account with this same email; they will be linked to your family automatically when they first sign in (within 7 days).')),
        actions: [
          FilledButton(
            key: const Key('invite-sent-done'),
            onPressed: () => Navigator.of(c, rootNavigator: true).pop(),
            child: Text(Ar.done),
          ),
        ],
      ),
    );
    _email.clear();
    _confirm.clear();
    _loadPending();
  }

  Future<void> _revoke(String email) async {
    if (!await confirmDialog(context, tr('إلغاء الدعوة', 'Cancel invitation'), tr('لن يتمكن $email من الانضمام بهذه الدعوة.', '$email will not be able to join with this invitation.'), destructive: true)) return;
    if (!mounted) return;
    await guard(context, () => Api.instance.rpc('revoke_parent_invite', {'p_email': email}));
    _loadPending();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('ربط حساب ولي أمر آخر', 'Link a parent account'))),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              Icon(Icons.family_restroom, size: 72, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 12),
              Text(
                tr('ادعُ الأب أو الأم لمتابعة تقدّم الأطفال وإدارة نجومهم ومكافآتهم معك. '
                'سيصله بريد فيه رابط للانضمام.', 'Invite the father or mother to follow the children\'s progress and manage their stars and rewards with you. They will receive an email with a link to join.'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: tr('بريد ولي الأمر الآخر', 'Other parent\'s email'), prefixIcon: Icon(Icons.email_outlined)),
                validator: (v) => _emailRe.hasMatch((v ?? '').trim()) ? null : tr('أدخل بريداً إلكترونياً صحيحاً', 'Enter a valid email address'),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _confirm,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: tr('تأكيد البريد الإلكتروني', 'Confirm email'), prefixIcon: Icon(Icons.mark_email_unread_outlined)),
                validator: (v) => (v ?? '').trim().toLowerCase() != _email.text.trim().toLowerCase()
                    ? tr('البريدان غير متطابقين', 'The emails do not match')
                    : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Icon(Icons.send),
                label: Text(tr('إرسال الدعوة', 'Send invitation')),
              ),
              if (_pending.isNotEmpty) ...[
                const SizedBox(height: 28),
                SectionTitle(tr('دعوات بانتظار القبول', 'Invitations waiting for acceptance')),
                Card(child: Column(children: [
                  for (final p in _pending)
                    ListTile(
                      leading: const Icon(Icons.hourglass_top),
                      title: Text(p['email'] as String, textDirection: TextDirection.ltr),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: tr('إعادة الإرسال', 'Resend'),
                          icon: const Icon(Icons.forward_to_inbox),
                          onPressed: _busy ? null : () => _send(p['email'] as String),
                        ),
                        IconButton(
                          tooltip: tr('إلغاء الدعوة', 'Cancel invitation'),
                          icon: const Icon(Icons.close),
                          onPressed: () => _revoke(p['email'] as String),
                        ),
                      ]),
                    ),
                ])),
              ],
            ]),
          ),
        ),
      );
}
