import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/ar.dart';

/// Branded welcome shown each time the app opens. The skip button appears after
/// three seconds; tapping it continues to sign-in (or straight home when already signed in).
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onDone, this.skipDelay = const Duration(seconds: 3)});
  final VoidCallback onDone;
  final Duration skipDelay;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool showSkip = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.skipDelay, () {
      if (mounted) setState(() => showSkip = true);
    });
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
          Semantics(
            label: '${Ar.appName} – كل إنجاز يستاهل نجمة',
            image: true,
            child: Image.asset('assets/welcome/welcome.jpg', fit: BoxFit.cover, alignment: Alignment.topCenter),
          ),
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
                  icon: const Icon(Icons.arrow_back_rounded),   // points "forward" in right-to-left
                  label: const Text('تخطي'),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
