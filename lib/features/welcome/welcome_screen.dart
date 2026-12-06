import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/ar.dart';
import '../../l10n/lang.dart';

/// Branded welcome shown each time the app opens. The skip button appears after
/// three seconds; tapping it continues to sign-in (or straight home when already signed in).
class NjoomiIntro extends StatefulWidget {
  const NjoomiIntro({super.key, required this.onDone, this.skipDelay = const Duration(seconds: 3)});
  final VoidCallback onDone;
  final Duration skipDelay;

  @override
  State<NjoomiIntro> createState() => _NjoomiIntroState();
}

class _NjoomiIntroState extends State<NjoomiIntro> {
  bool showSkip = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.skipDelay == Duration.zero) {
      showSkip = true;
    } else {
      _timer = Timer(widget.skipDelay, () {
        if (mounted) setState(() => showSkip = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).padding;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: const Color(0xFF026F63),
        body: Stack(fit: StackFit.expand, children: [
          // Once skipping is allowed, a tap anywhere on the picture continues too.
          GestureDetector(
            onTap: () {
              if (showSkip) widget.onDone();
            },
            child: Semantics(
            label: tr('${Ar.appName} – كل إنجاز يستاهل نجمة', '${Ar.appName} – every achievement deserves a star'),
            image: true,
            // Portrait fills the screen; landscape (iPad on its side, desktop) shows the whole picture.
            child: Image.asset('assets/welcome/welcome.jpg',
                fit: MediaQuery.of(context).size.aspectRatio > 0.8 ? BoxFit.contain : BoxFit.cover,
                alignment: Alignment.topCenter),
          )),
          PositionedDirectional(
            end: 16,
            top: pad.top + 12,
            child: AnimatedOpacity(
              opacity: showSkip ? 1 : 0,
              duration: const Duration(milliseconds: 400),
              child: IgnorePointer(
                ignoring: !showSkip,
                child: FilledButton.icon(
                  key: const Key('welcome-skip'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.92),
                    foregroundColor: const Color(0xFF0B5D4F),
                    minimumSize: const Size(96, 46),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  onPressed: widget.onDone,
                  icon: const Icon(Icons.arrow_forward_rounded),   // mirrored in right-to-left, so it points left (forward)
                  label: Text(tr('تخطي', 'Skip')),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
