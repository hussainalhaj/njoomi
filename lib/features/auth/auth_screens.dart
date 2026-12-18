import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api.dart';
import '../../core/google_auth.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'device_screens.dart';
import '../../l10n/lang.dart';

/// First screen after the intro: choose to continue as a parent or as a child.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final err = ref.watch(sessionProvider).error;
    final quick = ref.watch(sessionProvider).quickEmail;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Align(alignment: AlignmentDirectional.centerEnd, child: LanguageButton()),
                const BrandMark(size: 80),
                const SizedBox(height: 28),
                Text(tr('أهلاً بك! من أنت؟', 'Welcome! Who are you?'), textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 24),
                if (err != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(err, textAlign: TextAlign.center)),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: _RoleCard(
                      key: const Key('role-parent'),
                      image: 'assets/welcome/parents.png',
                      label: tr('ولي الأمر', 'Parent'),
                      hint: tr('تسجيل الدخول أو إنشاء حساب', 'Sign in or create an account'),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _RoleCard(
                      key: const Key('role-child'),
                      image: 'assets/welcome/ali_face.png',
                      label: tr('الطفل', 'Child'),
                      hint: tr('أدخل رمز جهازك', 'Enter your device code'),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PairDeviceScreen())),
                    ),
                  ),
                ]),
                if (quick != null) ...[
                  const SizedBox(height: 24),
                  QuickSignInButton(email: quick),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Sign in with fingerprint / face" for the parent this phone remembers after sign-out.
class QuickSignInButton extends ConsumerStatefulWidget {
  const QuickSignInButton({super.key, required this.email, this.auto = false});
  final String email;
  /// Ask for the fingerprint as soon as the button appears (the sign-in screen does).
  final bool auto;
  @override
  ConsumerState<QuickSignInButton> createState() => _QuickSignInButtonState();
}

class _QuickSignInButtonState extends ConsumerState<QuickSignInButton> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.auto) WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await guard(context, () => ref.read(sessionProvider.notifier).quickSignIn());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('أهلاً بعودتك', 'Welcome back'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(widget.email, textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('quick-signin'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              onPressed: _busy ? null : _go,
              icon: _busy
                  ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.fingerprint, size: 30),
              label: Text(tr('الدخول بالبصمة', 'Sign in with fingerprint'), style: const TextStyle(fontSize: 17)),
            ),
            TextButton(
              onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).forgetQuick(),
              child: Text(tr('لست أنت؟ استخدم حساباً آخر', 'Not you? Use another account')),
            ),
          ]),
        ),
      );
}

/// "Continue with Google" plus the consent line (a new Google user is creating a parent account).
class GoogleSignInSection extends ConsumerStatefulWidget {
  const GoogleSignInSection({super.key});
  @override
  ConsumerState<GoogleSignInSection> createState() => _GoogleSignInSectionState();
}

class _GoogleSignInSectionState extends ConsumerState<GoogleSignInSection> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    final ok = await guard(context, () => ref.read(sessionProvider.notifier).signInWithGoogle());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    if (!GoogleAuth.supported) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GoogleButton(onPressed: _go, busy: _busy),
      const SizedBox(height: 6),
      TextButton(
        onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const PolicySheet()),
        child: Text(
          tr('بالمتابعة باستخدام Google توافق على سياسة الخصوصية وشروط الاستخدام، وأنك ولي الأمر المسؤول عن حسابات أطفالك.',
              'By continuing with Google you accept the Privacy Policy and Terms of Use, and you are the parent responsible for your children\'s accounts.'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ]);
  }
}

/// A thin "or" divider between sign-in methods.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          const Expanded(child: Divider()),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(tr('أو', 'or'))),
          const Expanded(child: Divider()),
        ]),
      );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({super.key, required this.image, required this.label, required this.hint, required this.onTap});
  final String image, label, hint;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
        elevation: 4,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: Brand.gold.withValues(alpha: 0.6), width: 2)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
            child: Column(children: [
              AspectRatio(
                aspectRatio: 1,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFFFF4D6),
                    boxShadow: [BoxShadow(color: Brand.emerald.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 8))],
                  ),
                  child: ClipOval(child: Image.asset(image, fit: BoxFit.cover)),
                ),
              ),
              const SizedBox(height: 14),
              Text(label, textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary)),
              const SizedBox(height: 4),
              Text(hint, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}

String? _emailValidator(String? v) =>
    v == null || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim()) ? tr('أدخل بريداً إلكترونياً صحيحاً', 'Enter a valid email address') : null;

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.onChildDevice = false});
  /// True when a parent signs in on a paired child device (admin mode).
  final bool onChildDevice;
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false, _obscure = true;

  @override
  void initState() {
    super.initState();
    final q = ref.read(sessionProvider).quickEmail;
    if (q != null && !widget.onChildDevice) _email.text = q;
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ctl = ref.read(sessionProvider.notifier);
    final ok = await guard(context, () async {
      if (widget.onChildDevice) {
        await ctl.parentSignInOnChildDevice(_email.text, _pass.text);
      } else {
        await ctl.signIn(_email.text, _pass.text);
      }
      return true;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true) {
      // Leave nothing typed behind on a shared device (the web keeps text fields in the page).
      _pass.clear();
      _email.clear();
      FocusManager.instance.primaryFocus?.unfocus();
      TextInput.finishAutofillContext(shouldSave: false);
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.onChildDevice ? Ar.parentMode : Ar.login)),
        body: MascotBackground(child: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              const BrandMark(size: 72),
              const SizedBox(height: 28),
              if (!widget.onChildDevice && ref.watch(sessionProvider).quickEmail != null) ...[
                QuickSignInButton(email: ref.watch(sessionProvider).quickEmail!, auto: true),
                const SizedBox(height: 16),
                Text(tr('أو بكلمة المرور', 'or with your password'), textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: Ar.email, prefixIcon: Icon(Icons.email_outlined)),
                validator: _emailValidator,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _pass,
                obscureText: _obscure,
                textDirection: TextDirection.ltr,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: Ar.password,
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? tr('إظهار', 'Show') : tr('إخفاء', 'Hide'),
                    icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) => (v ?? '').isEmpty ? Ar.required : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ForgotPasswordScreen())),
                  child: Text(Ar.forgotPassword),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _busy ? null : _submit,
                  child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(Ar.login)),
              if (!widget.onChildDevice && GoogleAuth.supported) ...[
                const OrDivider(),
                const GoogleSignInSection(),
              ],
              if (!widget.onChildDevice) ...[
                const SizedBox(height: 18),
                Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(tr('ما عندك حساب بعد؟', 'No account yet?')),
                  TextButton(
                    key: const Key('go-register'),
                    onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
                    child: Text(tr('اضغط هنا للتسجيل', 'Click here to register'), style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ]),
              ],
            ]),
          ),
        )),
      );
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _obscure = true;
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _busy = false, _agreed = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!_agreed) {
      toast(context, tr('يجب الموافقة على سياسة الخصوصية وشروط الاستخدام', 'You must accept the Privacy Policy and Terms of Use'), error: true);
      return;
    }
    setState(() => _busy = true);
    final needsVerify = await guard(context, () => ref.read(sessionProvider.notifier).register(_email.text, _pass.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (needsVerify != null) _forgetPasswords();
    if (needsVerify == true) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('تأكيد البريد الإلكتروني', 'Confirm email')),
          content: Text(Ar.checkEmail),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(Ar.done))],
        ),
      );
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
    } else if (needsVerify == false) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  /// Leave no typed password in the page (the web keeps text fields in the document) — UAT NJM-023.
  void _forgetPasswords() {
    _pass.clear();
    _pass2.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    TextInput.finishAutofillContext(shouldSave: false);
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _pass2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(Ar.createAccount)),
        body: MascotBackground(child: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              Text(tr('حساب ولي الأمر', 'Parent account'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(tr('لا يحتاج الأطفال إلى بريد إلكتروني. ستربط أجهزتهم لاحقاً برمز.', 'Children do not need an email. You will link their devices later with a code.')),
              const SizedBox(height: 20),
              if (GoogleAuth.supported) ...[
                const GoogleSignInSection(),
                const OrDivider(),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: Ar.email, prefixIcon: Icon(Icons.email_outlined)),
                validator: _emailValidator,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _pass,
                obscureText: _obscure,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: Ar.password, helperText: tr('8 أحرف على الأقل، وتتضمن رقماً', 'At least 8 characters, including a number'),
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? tr('إظهار', 'Show') : tr('إخفاء', 'Hide'),
                      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    )),
                validator: (v) => (v ?? '').isEmpty
                    ? Ar.required
                    : v!.length < 8 || !RegExp(r'\d').hasMatch(v) ? Ar.errors['weak_password'] : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _pass2,
                obscureText: _obscure,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: tr('تأكيد كلمة المرور', 'Confirm password'), prefixIcon: Icon(Icons.lock_outline)),
                validator: (v) => v != _pass.text ? tr('كلمتا المرور غير متطابقتين', 'The passwords do not match') : null,
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: _agreed,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(() => _agreed = v ?? false),
                title: Text(tr('أوافق على سياسة الخصوصية وشروط الاستخدام، وأنا ولي الأمر المسؤول عن حسابات أطفالي.', 'I accept the Privacy Policy and Terms of Use, and I am the parent responsible for my children\'s accounts.')),
              ),
              TextButton(
                onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true,
                    builder: (_) => const PolicySheet()),
                child: Text(tr('قراءة سياسة الخصوصية وشروط الاستخدام', 'Read the Privacy Policy and Terms of Use')),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _busy ? null : _submit,
                  child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(Ar.createAccount)),
              const SizedBox(height: 16),
              Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(tr('عندك حساب؟', 'Already have an account?')),
                TextButton(
                  onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
                  child: Text(tr('تسجيل الدخول', 'Sign in'), style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
            ]),
          ),
        )),
      );
}

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(Ar.forgotPassword)),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(tr('أدخل بريدك الإلكتروني وسنرسل لك رابطاً لإعادة تعيين كلمة المرور.', 'Enter your email and we will send you a link to reset your password.')),
            const SizedBox(height: 16),
            TextFormField(controller: _email, textDirection: TextDirection.ltr, keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: Ar.email), validator: _emailValidator),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      if (!_form.currentState!.validate()) return;
                      setState(() => _busy = true);
                      final ok = await guard(context, () async {
                        await ref.read(sessionProvider.notifier).resetPassword(_email.text);
                        return true;
                      });
                      if (!mounted) return;
                      setState(() => _busy = false);
                      if (ok == true) {
                        toast(context, Ar.resetSent);
                        Navigator.pop(context);
                      }
                    },
              child: Text(tr('إرسال الرابط', 'Send link')),
            ),
          ]),
        ),
      );
}

/// Shown when the user opens a password-recovery link.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, this.invited = false});
  /// True for a parent who opened an email invitation: they choose their first password here.
  final bool invited;
  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _p = TextEditingController();
  final _p2 = TextEditingController();

  @override
  void dispose() {
    _p.dispose();
    _p2.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !widget.invited,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.invited ? tr('أهلاً بك في نجومي', 'Welcome to NJOOMI') : tr('كلمة مرور جديدة', 'New password')),
            automaticallyImplyLeading: !widget.invited,
          ),
          body: MascotBackground(
            child: ListView(padding: const EdgeInsets.all(24), children: [
              if (widget.invited) ...[
                const BrandMark(size: 72),
                const SizedBox(height: 16),
                Text(tr('تمت دعوتك لمتابعة أطفال عائلتك. أنشئ كلمة مرور لحسابك لتدخل بها لاحقاً من أي جهاز.', 'You were invited to follow your family\'s children. Create a password for your account so you can sign in later from any device.'),
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(Supabase.instance.client.auth.currentUser?.email ?? '',
                    textAlign: TextAlign.center, textDirection: TextDirection.ltr,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 20),
              ],
              TextField(controller: _p, obscureText: true, textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: Ar.password, helperText: tr('8 أحرف على الأقل، وتتضمن رقماً', 'At least 8 characters, including a number'),
                      prefixIcon: Icon(Icons.lock_outline))),
              const SizedBox(height: 14),
              TextField(controller: _p2, obscureText: true, textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: tr('تأكيد كلمة المرور', 'Confirm password'), prefixIcon: Icon(Icons.lock_outline))),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () async {
                  if (_p.text.length < 8 || !RegExp(r'\d').hasMatch(_p.text)) {
                    toast(context, Ar.errors['weak_password']!, error: true);
                    return;
                  }
                  if (_p.text != _p2.text) {
                    toast(context, tr('كلمتا المرور غير متطابقتين', 'The passwords do not match'), error: true);
                    return;
                  }
                  final ok = await guard(context, () async {
                    try {
                      await Supabase.instance.client.auth.updateUser(UserAttributes(
                        password: _p.text,
                        data: widget.invited ? {'njoomi_password_set': true} : null,
                      ));
                    } catch (e) {
                      throw mapError(e);
                    }
                    return true;
                  }, success: widget.invited ? tr('تم إنشاء حسابك', 'Your account is ready') : tr('تم تغيير كلمة المرور', 'Password changed'));
                  if (ok == true) {
                    _p.clear();
                    _p2.clear();
                    FocusManager.instance.primaryFocus?.unfocus();
                    TextInput.finishAutofillContext(shouldSave: false);
                  }
                  if (ok == true && context.mounted) Navigator.pop(context);
                },
                child: Text(widget.invited ? tr('إنشاء كلمة المرور والدخول', 'Create password and continue') : Ar.save),
              ),
            ]),
          ),
        ),
      );
}

class PolicySheet extends StatelessWidget {
  const PolicySheet({super.key});
  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(24), children: [
          Text(tr('سياسة الخصوصية', 'Privacy Policy'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          SizedBox(height: 12),
          Text(
              tr('• نجمع فقط ما يلزم لتشغيل التطبيق: بريد ولي الأمر، أسماء الأطفال وأعمارهم الاختيارية، الأنشطة والنجوم والمكافآت، وصور اختيارية.\n'
              '• لا إعلانات، ولا تتبع سلوكي من أطراف ثالثة، ولا تتبع للموقع، ولا ملفات عامة للأطفال، ولا مراسلة بين الأطفال.\n'
              '• بيانات كل عائلة معزولة تماماً عن العائلات الأخرى، والصور محفوظة في تخزين خاص.\n'
              '• يمكن لولي الأمر تصدير بيانات العائلة أو حذفها نهائياً في أي وقت من الإعدادات.\n'
              '• النجوم وحدات تشجيعية داخل العائلة لا تُشترى ولا تُباع؛ المكافآت النقدية يقدّمها ولي الأمر بنفسه خارج التطبيق.', '• We collect only what the app needs to work: the parent\'s email, children\'s names and optional ages, activities, stars and rewards, and optional photos.\n' '• No ads, no third-party behavioural tracking, no location tracking, no public child profiles and no messaging between children.\n' '• Each family\'s data is fully separated from other families, and photos are kept in private storage.\n' '• The family owner can export the family\'s data or delete it permanently at any time from Settings.\n' '• Stars are encouragement units inside the family and cannot be bought or sold; cash rewards are given by the parent personally, outside the app.')),
          SizedBox(height: 20),
          Text(tr('شروط الاستخدام', 'Terms of Use'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          SizedBox(height: 12),
          Text(
              tr('• يُنشئ ولي الأمر حسابات الأطفال ويتحمل مسؤوليتها.\n'
              '• لا يجوز ربط الاحتياجات الأساسية للطفل بالنجوم.\n'
              '• يستطيع مالك العائلة حذف حسابه وكل بيانات العائلة وصورها نهائياً في أي وقت من الإعدادات.', '• The parent creates the children\'s accounts and is responsible for them.\n' '• A child\'s basic needs must never be tied to stars.\n' '• The family owner can permanently delete their account and all family data and photos at any time from Settings.')),
        ]),
      );
}
