import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session.dart';
import '../../core/widgets.dart';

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
        !await confirmDialog(context, 'رفض الدعوة', 'لن تنضم إلى هذه العائلة. يمكنك إنشاء عائلتك الخاصة بدلاً من ذلك.',
            ok: 'رفض', destructive: true)) {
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
                  Text('${inv['inviter_name'] ?? 'ولي أمر'} دعاك للانضمام إلى ${inv['family_name'] ?? 'عائلته'}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  const Text(
                    'عند القبول سترى الأطفال ونجومهم ومكافآتهم، وتستطيع الموافقة على المهام والمكافآت. '
                    'إذا لم تكن تعرف صاحب الدعوة فاضغط «رفض».',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    key: const Key('invite-accept'),
                    onPressed: _busy ? null : () => _answer(true),
                    icon: const Icon(Icons.check),
                    label: const Text('قبول الانضمام'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('invite-decline'),
                    onPressed: _busy ? null : () => _answer(false),
                    icon: const Icon(Icons.close),
                    label: const Text('رفض'),
                  ),
                  const SizedBox(height: 18),
                  TextButton(
                    onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).signOut(),
                    child: const Text('تسجيل الخروج'),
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
              child: Text('لم تعد لديك صلاحية الوصول إلى $familyName. أزالك مالك العائلة من قائمة أولياء الأمور.',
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
                  Text('لم تعد لديك صلاحية الوصول إلى $familyName', textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  const Text('أزالك مالك العائلة من قائمة أولياء الأمور، لذلك لم تعد ترى الأطفال أو بياناتهم. '
                      'يمكنك إنشاء عائلة جديدة، أو طلب دعوة جديدة من مالك العائلة.', textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: () => ref.read(sessionProvider.notifier).clearRemovalNotice(),
                    child: const Text('إنشاء عائلة جديدة'),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                    child: const Text('تسجيل الخروج'),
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
