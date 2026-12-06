import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session.dart';
import '../../core/widgets.dart';
import '../../l10n/ar.dart';
import 'auth_screens.dart';

/// Child device: enter the parent-generated pairing code.
class PairDeviceScreen extends ConsumerStatefulWidget {
  const PairDeviceScreen({super.key});
  @override
  ConsumerState<PairDeviceScreen> createState() => _PairDeviceScreenState();
}

class _PairDeviceScreenState extends ConsumerState<PairDeviceScreen> {
  final _code = TextEditingController();
  bool _busy = false;

  Future<void> _pair() async {
    if (_code.text.trim().length < 6) {
      toast(context, 'الرمز يتكون من 6 أحرف أو أرقام على الأقل. اطلبه من ولي أمرك.', error: true);
      return;
    }
    setState(() => _busy = true);
    final ok = await guard(context, () async {
      await ref.read(sessionProvider.notifier).pairDevice(_code.text);
      return true;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok == true && Navigator.canPop(context)) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(sessionProvider).mode;
    return Scaffold(
      appBar: AppBar(
        title: const Text(Ar.pairDevice),
        actions: [
          if (mode == AppMode.childPairing)
            TextButton(onPressed: () => ref.read(sessionProvider.notifier).signOut(), child: const Text(Ar.back)),
        ],
      ),
      body: MascotBackground(child: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Center(child: ClipOval(child: Image.asset('assets/welcome/ali_face.png', width: 110, height: 110, fit: BoxFit.cover))),
          const SizedBox(height: 16),
          if (mode == AppMode.childPairing)
            const Text('هذا الجهاز غير مرتبط بأي طفل الآن، أو أُلغي وصوله.', textAlign: TextAlign.center),
          const Text(Ar.pairingHint, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          TextField(
            controller: _code,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            maxLength: 8,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))],
            style: const TextStyle(fontSize: 30, letterSpacing: 6, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(labelText: Ar.pairingCode, counterText: ''),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _pair(),
          ),
          if (_code.text.trim().isNotEmpty && _code.text.trim().length < 6)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('الرمز 6 أحرف على الأقل', textAlign: TextAlign.center),
            ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('pair-button'),
            onPressed: _busy || _code.text.trim().length < 6 ? null : _pair,
            child: const Text('ربط الجهاز'),
          ),
        ]),
      )),
    );
  }
}

/// Shared family device: pick a child profile (with optional PIN).
class ProfilePickerScreen extends ConsumerWidget {
  const ProfilePickerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(Ar.whoIsUsing)),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              padding: const EdgeInsets.all(20),
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              children: [
                for (final p in s.profiles)
                  Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _open(context, ref, p),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        ChildAvatar(photoPath: p['photo_path'] as String?, preset: p['avatar_preset'] as String?,
                            color: p['color'] as String?, size: 84),
                        const SizedBox(height: 10),
                        Text((p['nickname'] ?? p['name']) as String,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        if (p['has_pin'] == true) const Icon(Icons.lock_outline, size: 18, semanticLabel: 'محمي برمز'),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text(Ar.parentMode),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const LoginScreen(onChildDevice: true))),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, Map<String, dynamic> p) async {
    final ctl = ref.read(sessionProvider.notifier);
    if (p['has_pin'] == true && p['unlocked'] != true) {
      final pin = await showDialog<String>(context: context, builder: (_) => const PinDialog());
      if (pin == null || !context.mounted) return;
      final ok = await guard(context, () => ctl.selectChild(p['id'] as String, pin: pin));
      if (ok == false && context.mounted) toast(context, Ar.wrongPin, error: true);
    } else {
      await guard(context, () => ctl.selectChild(p['id'] as String));
    }
  }
}

class PinDialog extends StatefulWidget {
  const PinDialog({super.key});
  @override
  State<PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<PinDialog> {
  final _c = TextEditingController();
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text(Ar.enterPin),
        content: TextField(
          controller: _c,
          autofocus: true,
          obscureText: true,
          maxLength: 6,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 28, letterSpacing: 10),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text(Ar.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text(Ar.confirm)),
        ],
      );
}
