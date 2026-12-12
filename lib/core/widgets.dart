import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/ar.dart';
import '../l10n/lang.dart';
import 'api.dart';
import 'format.dart';
import 'live.dart';
import 'media.dart';
import 'theme.dart';

// ---------------------------------------------------------------- icons & avatars
const activityIcons = <String, IconData>{
  'prayer': Icons.self_improvement,
  'mosque': Icons.mosque,
  'quran': Icons.auto_stories,
  'homework': Icons.edit_note,
  'study': Icons.school,
  'school': Icons.school,
  'book': Icons.menu_book,
  'story': Icons.record_voice_over,
  'heart': Icons.favorite,
  'help': Icons.volunteer_activism,
  'home': Icons.home,
  'bed': Icons.bed,
  'toys': Icons.toys,
  'tooth': Icons.clean_hands,
  'health': Icons.health_and_safety,
  'sport': Icons.directions_run,
  'food': Icons.restaurant,
  'skill': Icons.lightbulb,
  'screen': Icons.phonelink_off,
  'project': Icons.science,
  'star': Icons.star_rounded,
  // rewards
  'gift': Icons.card_giftcard,
  'icecream': Icons.icecream,
  'movie': Icons.movie,
  'game': Icons.sports_esports,
  'restaurant': Icons.restaurant,
  'family': Icons.family_restroom,
  'toy': Icons.smart_toy,
  'trip': Icons.park,
  'crown': Icons.workspace_premium,
  'cash': Icons.payments,
  'savings': Icons.savings,
  'burger': Icons.lunch_dining,
  'shopping': Icons.shopping_bag,
  'cafe': Icons.local_cafe,
  'bowling': Icons.sports,
  'package': Icons.inventory_2,
  'art': Icons.palette,
  'car': Icons.directions_car,
  'flight': Icons.flight,
  'pool': Icons.pool,
  // achievements
  'sun': Icons.wb_sunny,
  'trophy': Icons.emoji_events,
  'fire': Icons.local_fire_department,
  'medal': Icons.military_tech,
};

IconData iconFor(String? key) => activityIcons[key] ?? Icons.star_rounded;

const avatarPresets = <String, String>{
  'star': '⭐', 'lion': '🦁', 'cat': '🐱', 'panda': '🐼', 'fox': '🦊', 'rabbit': '🐰', 'bear': '🐻',
  'tiger': '🐯', 'koala': '🐨', 'unicorn': '🦄', 'turtle': '🐢', 'owl': '🦉', 'whale': '🐳', 'moon': '🌙',
  'rocket': '🚀', 'flower': '🌸',
};

class ChildAvatar extends StatelessWidget {
  const ChildAvatar({super.key, this.photoPath, this.preset, this.color, this.size = 56, this.label});
  final String? photoPath, preset, color, label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bg = Brand.parse(color).withValues(alpha: 0.18);
    final fallback = Center(child: Text(avatarPresets[preset] ?? '⭐', style: TextStyle(fontSize: size * 0.5)));
    return Semantics(
      label: label,
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle,
            border: Border.all(color: Brand.parse(color), width: 2)),
        clipBehavior: Clip.antiAlias,
        child: photoPath == null
            ? fallback
            : FutureBuilder<String?>(
                future: Media.signedUrl(photoPath),
                builder: (c, s) => s.data == null
                    ? fallback
                    : Image.network(s.data!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------- stars
class StarCount extends StatelessWidget {
  const StarCount(this.value, {super.key, this.size = 18, this.color});
  final num value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: fmtStars(value),
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.star_rounded, color: Brand.gold, size: size + 4),
        const SizedBox(width: 4),
        Text(fmtNum(value), style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: color)),
      ]),
    );
  }
}

// ---------------------------------------------------------------- states
class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      Center(child: Semantics(label: Ar.loading, child: const CircularProgressIndicator()));
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, String? text, this.icon = Icons.star_border_rounded, this.action}) : _text = text;
  final String? _text;
  String get text => _text ?? Ar.nothingHere;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 64, color: Brand.gold),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => EmptyView(
        text: mapError(error).message,
        icon: mapError(error).isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
        action: onRetry == null ? null : OutlinedButton(onPressed: onRetry, child: Text(Ar.retry)),
      );
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, this.at});
  final DateTime? at;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: Brand.warning.withValues(alpha: 0.15),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          const Icon(Icons.cloud_off_rounded, size: 18, color: Brand.warning),
          const SizedBox(width: 8),
          Expanded(child: Text(
              '${Ar.offlineCached}${at == null ? '' : ' (${timeLabel(at!.toIso8601String())})'}',
              style: const TextStyle(color: Brand.warning, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Loads data with a future, shows loading / error / content, supports pull-to-refresh.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  late Future<T> _f = _track(widget.load());
  T? _last;
  bool _hasLast = false;
  StreamSubscription<void>? _live;

  @override
  void initState() {
    super.initState();
    // Live updates: quietly reload when family data changes on another device.
    _live = LiveSync.instance.changes.listen((_) {
      if (mounted) reload();
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    super.dispose();
  }

  Future<T> _track(Future<T> f) => f.then((v) {
        _last = v;
        _hasLast = true;
        return v;
      });

  /// Reloads; keeps showing the current data (no spinner) until the new data arrives.
  Future<void> reload() async {
    final f = _track(widget.load());
    setState(() => _f = f);
    try {
      await f;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (c, s) {
          if (s.connectionState != ConnectionState.done) {
            return _hasLast ? widget.builder(c, _last as T, reload) : const LoadingView();
          }
          if (s.hasError) {
            return _hasLast ? widget.builder(c, _last as T, reload) : ErrorView(s.error!, onRetry: reload);
          }
          return widget.builder(c, s.data as T, reload);
        },
      );
}

// ---------------------------------------------------------------- feedback helpers
void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w600)),
      backgroundColor: error ? Brand.danger : Brand.emeraldDark,
    ));
}

/// Runs an async action with a busy guard; shows the Arabic error on failure.
Future<T?> guard<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  try {
    final r = await action();
    if (success != null && context.mounted) toast(context, success);
    return r;
  } catch (e) {
    if (context.mounted) toast(context, mapError(e).message, error: true);
    return null;
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String body,
    {String? ok, bool destructive = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Ar.cancel)),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: Brand.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok ?? Ar.confirm),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<String?> promptText(BuildContext context, String title,
    {String? label, String initial = '', bool requiredField = true, TextInputType? keyboard}) async {
  final ctl = TextEditingController(text: initial);
  final key = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Form(
        key: key,
        child: TextFormField(
          controller: ctl,
          autofocus: true,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label ?? Ar.reason),
          validator: (v) => requiredField && (v == null || v.trim().length < 2) ? Ar.required : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(Ar.cancel)),
        FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, ctl.text.trim());
            },
            child: Text(Ar.confirm)),
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
        child: Row(children: [
          Expanded(
              child: Semantics(
                  header: true,
                  child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)))),
          if (trailing != null) trailing!,
        ]),
      );
}

class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, required this.icon, this.color, this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: color ?? Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}

/// Status chip that uses icon + text, never colour alone.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status; // available | pending | done | review | excused | not_required
  @override
  Widget build(BuildContext context) {
    final (IconData i, String t, Color c) = switch (status) {
      'pending' => (Icons.hourglass_top_rounded, Ar.stPending, Brand.warning),
      'done' => (Icons.check_circle_rounded, Ar.stDone, Brand.success),
      'review' => (Icons.replay_rounded, Ar.stReview, Brand.danger),
      'excused' => (Icons.do_not_disturb_on_outlined, Ar.stExcused, Colors.blueGrey),
      'not_required' => (Icons.remove_circle_outline, Ar.stNotRequired, Colors.blueGrey),
      'offline' => (Icons.cloud_upload_outlined, Ar.waitingConnection, Colors.blueGrey),
      _ => (Icons.radio_button_unchecked, Ar.stAvailable, Theme.of(context).colorScheme.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 16, color: c),
        const SizedBox(width: 4),
        Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12.5)),
      ]),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 96});
  final double size;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Brand.emerald,
            borderRadius: BorderRadius.circular(size * 0.3),
            boxShadow: [BoxShadow(color: Brand.emerald.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 10))],
          ),
          child: Icon(Icons.star_rounded, color: Brand.gold, size: size * 0.7),
        ),
        const SizedBox(height: 14),
        Text(Ar.appName, style: TextStyle(fontSize: size * 0.38, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.primary)),
        Text(Ar.slogan, style: Theme.of(context).textTheme.titleSmall),
      ]);
}


/// Puts the faded Ali mascot picture behind a screen (sign-in, sign-up and child code screens).
class MascotBackground extends StatelessWidget {
  const MascotBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.16,
              child: Image.asset('assets/welcome/ali_bg.jpg', fit: BoxFit.cover, alignment: Alignment.center),
            ),
          ),
        ),
        child,
      ]);
}



/// Switches between العربية and English (UAT NJM-012).
class LanguageButton extends ConsumerWidget {
  const LanguageButton({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final en = ref.watch(langProvider) == 'en';
    return TextButton.icon(
      key: const Key('language-button'),
      onPressed: () => setLanguage(ref, en ? 'ar' : 'en'),
      icon: const Icon(Icons.translate),
      label: Text(en ? 'العربية' : 'English'),
    );
  }
}
