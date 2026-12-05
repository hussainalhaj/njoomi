import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njoomi/core/theme.dart';
import 'package:njoomi/core/widgets.dart';
import 'package:njoomi/l10n/ar.dart';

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
}
