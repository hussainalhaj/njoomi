import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../l10n/lang.dart';

/// Shown to a parent who has no family yet but was invited by email (UAT NJM-006):
/// nothing is shared with them until they tap Accept.
class InviteOfferScreen extends ConsumerStatefulWidget {
  const InviteOfferScreen({super.key});
  @override
  ConsumerState<InviteOfferScreen> createState() => _InviteOfferScreenState();
}

class _InviteOfferScreenState extends ConsumerState<InviteOfferScreen> {
  bool _busy = false;

  Future<void> _answer(bool accept) async {
    if (!accept &&
        !await confirmDialog(context, tr('رفض الدعوة', 'Decline invitation'), tr('لن تنضم إلى هذه العائلة. يمكنك إنشاء عائلتك الخاصة بدلاً من ذلك.', 'You will not join this family. You can create your own family instead.'),
            ok: tr('رفض', 'Decline'), destructive: true)) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    await guard(context, () => ref.read(sessionProvider.notifier).answerInvite(accept));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final inv = s.invite ?? const {};
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: MascotBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (s.removedFrom != null) ...[
                    _RemovedBanner(familyName: s.removedFrom!),
                    const SizedBox(height: 16),
                  ],
                  const BrandMark(size: 80),
                  const SizedBox(height: 24),
                  Icon(Icons.family_restroom, size: 64, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text(tr('${inv['inviter_name'] ?? 'ولي أمر'} دعاك للانضمام إلى ${inv['family_name'] ?? 'عائلته'}', '${inv['inviter_name'] ?? 'A parent'} invited you to join ${inv['family_name'] ?? 'their family'}'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  Text(
                    tr('عند القبول سترى الأطفال ونجومهم ومكافآتهم، وتستطيع الموافقة على المهام والمكافآت. '
                    'إذا لم تكن تعرف صاحب الدعوة فاضغط «رفض».', 'When you accept, you will see the children, their stars and rewards, and you can approve tasks and rewards. If you do not know who sent the invitation, tap Decline.'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    key: const Key('invite-accept'),
                    onPressed: _busy ? null : () => _answer(true),
                    icon: const Icon(Icons.check),
                    label: Text(tr('قبول الانضمام', 'Accept and join')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('invite-decline'),
                    onPressed: _busy ? null : () => _answer(false),
                    icon: const Icon(Icons.close),
                    label: Text(tr('رفض', 'Decline')),
                  ),
                  const SizedBox(height: 18),
                  TextButton(
                    onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).signOut(),
                    child: Text(tr('تسجيل الخروج', 'Sign out')),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One-time explanation for a co-parent who was removed from a family (UAT NJM-034).
class _RemovedBanner extends StatelessWidget {
  const _RemovedBanner({required this.familyName});
  final String familyName;
  @override
  Widget build(BuildContext context) => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(Icons.info_outline, color: Theme.of(context).colorScheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tr('لم تعد لديك صلاحية الوصول إلى $familyName. أزالك مالك العائلة من قائمة أولياء الأمور.', 'You no longer have access to $familyName. The family owner removed you from the list of parents.'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      );
}

/// Shown before the family setup when this parent was removed from a family.
class RemovedNoticeScreen extends ConsumerWidget {
  const RemovedNoticeScreen({super.key, required this.familyName});
  final String familyName;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Icon(Icons.no_accounts_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(tr('لم تعد لديك صلاحية الوصول إلى $familyName', 'You no longer have access to $familyName'), textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  Text(tr('أزالك مالك العائلة من قائمة أولياء الأمور، لذلك لم تعد ترى الأطفال أو بياناتهم. '
                      'يمكنك إنشاء عائلة جديدة، أو طلب دعوة جديدة من مالك العائلة.', 'The family owner removed you from the list of parents, so you no longer see the children or their data. You can create a new family, or ask the family owner for a new invitation.'), textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: () => ref.read(sessionProvider.notifier).clearRemovalNotice(),
                    child: Text(tr('إنشاء عائلة جديدة', 'Create a new family')),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                    child: Text(tr('تسجيل الخروج', 'Sign out')),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// A sign-in link (invitation or email sign-in) that arrived in the web address, captured before start-up.
class PendingAuthLink {
  PendingAuthLink._(this.refreshToken, this.userId, this.email, this.type);
  final String refreshToken;
  final String userId;
  final String email;
  final String type;

  static PendingAuthLink? current;

  /// Reads `#access_token=…&refresh_token=…&type=invite` from the address the web app was opened with.
  static void capture(String fragment) {
    if (!fragment.contains('access_token=') || !fragment.contains('refresh_token=')) return;
    try {
      final q = Uri.splitQueryString(fragment.startsWith('/') ? fragment.substring(1) : fragment);
      final parts = (q['access_token'] ?? '').split('.');
      if (parts.length != 3) return;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
      current = PendingAuthLink._(q['refresh_token']!, payload['sub'] as String, (payload['email'] ?? '') as String,
          q['type'] ?? '');
    } catch (_) {
      current = null;
    }
  }
}
