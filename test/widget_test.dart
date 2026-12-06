import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njoomi/core/theme.dart';
import 'package:njoomi/core/widgets.dart';
import 'package:njoomi/features/welcome/welcome_screen.dart';
import 'package:njoomi/l10n/ar.dart';
import 'package:njoomi/l10n/lang.dart';

Widget host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: child)),
    );

void main() {
  testWidgets('status chip shows icon and text, not colour alone', (t) async {
    await t.pumpWidget(host(const StatusChip('pending')));
    expect(find.text(Ar.stPending), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
  });

  testWidgets('brand mark renders Arabic name in RTL', (t) async {
    await t.pumpWidget(host(const BrandMark()));
    expect(find.text(Ar.appName), findsOneWidget);
    expect(find.text(Ar.slogan), findsOneWidget);
    final dir = Directionality.of(t.element(find.text(Ar.appName)));
    expect(dir, TextDirection.rtl);
  });

  testWidgets('star count has an accessible label', (t) async {
    await t.pumpWidget(host(const StarCount(1250)));
    expect(find.bySemanticsLabel('1,250 ${Ar.star}'), findsOneWidget);
  });

  testWidgets('welcome skip button appears only after three seconds', (t) async {
    var done = false;
    await t.pumpWidget(host(NjoomiIntro(onDone: () => done = true)));
    final skip = find.byKey(const Key('welcome-skip'));
    expect(t.widget<AnimatedOpacity>(find.ancestor(of: skip, matching: find.byType(AnimatedOpacity))).opacity, 0);
    await t.tap(skip, warnIfMissed: false);
    expect(done, isFalse);
    await t.pump(const Duration(seconds: 3));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.widget<AnimatedOpacity>(find.ancestor(of: skip, matching: find.byType(AnimatedOpacity))).opacity, 1);
    await t.tap(skip);
    expect(done, isTrue);
  });

  testWidgets('English shows English text left-to-right', (t) async {
    Lang.code = 'en';
    addTearDown(() => Lang.code = 'ar');
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Directionality(textDirection: Lang.direction, child: const Scaffold(body: StatusChip('pending'))),
    ));
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('Waiting for approval'))), TextDirection.ltr);
  });
}
