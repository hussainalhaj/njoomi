import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:njoomi/features/child/star_blocks.dart';

void main() {
  group('Ali\'s Star Blocks', () {
    test('a full row clears and counts a line', () {
      final g = BlocksGame(Random(1));
      final line = Piece(const [Point(0, 0), Point(0, 1), Point(0, 2), Point(0, 3)], 0);
      g.tray[0] = line;
      expect(g.place(0, 7, 0), isEmpty);
      g.tray[0] = line;
      final cleared = g.place(0, 7, 4)!;
      expect(cleared.length, 8);
      expect(g.lines, 1);
      for (var c = 0; c < kBoard; c++) {
        expect(g.at(7, c), isNull);
      }
    });

    test('a row and a column at once clear together and score more', () {
      final g = BlocksGame(Random(2));
      for (var c = 0; c < 7; c++) {
        g.cells[0 * kBoard + c] = 1;
      }
      for (var r = 1; r < 8; r++) {
        g.cells[r * kBoard + 7] = 1;
      }
      g.tray[0] = const Piece([Point(0, 0)], 2);
      final before = g.score;
      expect(g.place(0, 0, 7)!.length, 15);
      expect(g.lines, 2);
      expect(g.score - before, greaterThan(30));
    });

    test('pieces cannot overlap or leave the board', () {
      final g = BlocksGame(Random(3));
      g.cells[0] = 0;
      const square = Piece([Point(0, 0), Point(0, 1), Point(1, 0), Point(1, 1)], 0);
      expect(g.fits(square, 0, 0), isFalse);
      expect(g.fits(square, 7, 0), isFalse);
      expect(g.fits(square, 0, 7), isFalse);
      expect(g.fits(square, 1, 1), isTrue);
    });

    test('a new tray always has a piece that fits, and the game ends when none does', () {
      final g = BlocksGame(Random(4));
      expect(g.tray.any((p) => p != null && g.fitsAnywhere(p)), isTrue);
      for (var i = 0; i < kBoard * kBoard; i++) {
        g.cells[i] = 0;
      }
      g.cells[0] = null;
      g.tray
        ..[0] = const Piece([Point(0, 0), Point(0, 1)], 1)
        ..[1] = null
        ..[2] = null;
      expect(g.over, isTrue);
    });
  });
}
