import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/lang.dart';

/// Ali's Star Blocks: drag pieces onto an 8×8 board; a full row or column clears.
/// Every 10 cleared lines earns a bonus star, up to the daily limit the parent set.
/// The server decides the stars (finish_game); this screen only reports the score and lines.

const int kBoard = 8;

const List<Color> kPieceColors = [
  Color(0xFF16A37F), Color(0xFFF5B82E), Color(0xFF3B82F6), Color(0xFF9333EA),
  Color(0xFFEC4899), Color(0xFFF97316), Color(0xFF06B6D4),
];

/// A piece: its cells as (row, col) from its top-left corner.
class Piece {
  const Piece(this.cells, this.color);
  final List<Point<int>> cells;
  final int color;
  int get rows => cells.map((c) => c.x).reduce(max) + 1;
  int get cols => cells.map((c) => c.y).reduce(max) + 1;
}

List<Point<int>> _shape(List<String> rows) => [
      for (var r = 0; r < rows.length; r++)
        for (var c = 0; c < rows[r].length; c++)
          if (rows[r][c] == '#') Point(r, c),
    ];

final List<List<Point<int>>> kShapes = [
  _shape(['#']),
  _shape(['##']), _shape(['#', '#']),
  _shape(['###']), _shape(['#', '#', '#']),
  _shape(['####']), _shape(['#', '#', '#', '#']),
  _shape(['#####']), _shape(['#', '#', '#', '#', '#']),
  _shape(['##', '##']),
  _shape(['###', '###', '###']),
  _shape(['#.', '##']), _shape(['.#', '##']), _shape(['##', '#.']), _shape(['##', '.#']),
  _shape(['#..', '###']), _shape(['..#', '###']), _shape(['###', '#..']), _shape(['###', '..#']),
  _shape(['#.', '#.', '##']), _shape(['.#', '.#', '##']), _shape(['##', '#.', '#.']), _shape(['##', '.#', '.#']),
  _shape(['###', '.#.']), _shape(['.#.', '###']), _shape(['#.', '##', '#.']), _shape(['.#', '##', '.#']),
  _shape(['##.', '.##']), _shape(['.##', '##.']), _shape(['#.', '##', '.#']), _shape(['.#', '##', '#.']),
];

/// The board and rules, kept apart from the widgets so they are easy to test.
class BlocksGame {
  BlocksGame([Random? rng]) : rng = rng ?? Random() {
    newTray();
  }
  final Random rng;
  final List<int?> cells = List<int?>.filled(kBoard * kBoard, null);
  final List<Piece?> tray = [null, null, null];
  int score = 0, lines = 0, combo = 0;

  int? at(int r, int c) => cells[r * kBoard + c];

  bool fits(Piece p, int row, int col) {
    for (final c in p.cells) {
      final r = row + c.x, k = col + c.y;
      if (r < 0 || k < 0 || r >= kBoard || k >= kBoard) return false;
      if (at(r, k) != null) return false;
    }
    return true;
  }

  bool fitsAnywhere(Piece p) {
    for (var r = 0; r <= kBoard - p.rows; r++) {
      for (var c = 0; c <= kBoard - p.cols; c++) {
        if (fits(p, r, c)) return true;
      }
    }
    return false;
  }

  Piece _random() => Piece(kShapes[rng.nextInt(kShapes.length)], rng.nextInt(kPieceColors.length));

  /// Three new pieces; at least one of them always fits, so the board never starts a round stuck.
  void newTray() {
    for (var i = 0; i < 3; i++) {
      tray[i] = _random();
    }
    for (var tries = 0; tries < 30 && !tray.any((p) => p != null && fitsAnywhere(p)); tries++) {
      tray[rng.nextInt(3)] = Piece(kShapes[rng.nextInt(9)], rng.nextInt(kPieceColors.length)); // a small line or dot
    }
  }

  /// Places tray piece [i]; returns the cleared cell indexes (empty if none), or null if it did not fit.
  List<int>? place(int i, int row, int col) {
    final p = tray[i];
    if (p == null || !fits(p, row, col)) return null;
    for (final c in p.cells) {
      cells[(row + c.x) * kBoard + col + c.y] = p.color;
    }
    score += p.cells.length;
    tray[i] = null;

    final full = <int>{};
    var n = 0;
    for (var r = 0; r < kBoard; r++) {
      if (List.generate(kBoard, (c) => at(r, c)).every((v) => v != null)) {
        n++;
        full.addAll(List.generate(kBoard, (c) => r * kBoard + c));
      }
    }
    for (var c = 0; c < kBoard; c++) {
      if (List.generate(kBoard, (r) => at(r, c)).every((v) => v != null)) {
        n++;
        full.addAll(List.generate(kBoard, (r) => r * kBoard + c));
      }
    }
    if (n > 0) {
      combo++;
      lines += n;
      score += 10 * n * n * combo; // more lines at once, and clears in a row, score more
      for (final k in full) {
        cells[k] = null;
      }
    } else {
      combo = 0;
    }
    if (tray.every((t) => t == null)) newTray();
    return full.toList();
  }

  bool get over => tray.every((p) => p == null || !fitsAnywhere(p));
}

class StarBlocksScreen extends StatefulWidget {
  const StarBlocksScreen({super.key, required this.childId, required this.status});
  final String childId;
  final Map<String, dynamic> status;
  @override
  State<StarBlocksScreen> createState() => _StarBlocksScreenState();
}

class _StarBlocksScreenState extends State<StarBlocksScreen> {
  late BlocksGame game;
  String? session;
  bool _finished = false;
  int _starsToday = 0;
  int? _dragging;
  Offset? _finger;
  Point<int>? _hover;
  Set<int> _flash = {};
  final _boardKey = GlobalKey();
  final _stackKey = GlobalKey();

  int get dailyStars => asInt(widget.status['daily_stars']);
  int get perStar => max(asInt(widget.status['lines_per_star']), 1);
  int get best => max(asInt(widget.status['best_score']), game.score);

  @override
  void initState() {
    super.initState();
    _starsToday = asInt(widget.status['stars_today']);
    _start();
  }

  Future<void> _start() async {
    game = BlocksGame();
    _finished = false;
    session = null;
    try {
      session = await Api.instance.rpc<String>('start_game', {'p_child': widget.childId, 'p_game': 'blocks'});
    } catch (e) {
      if (mounted) toast(context, tr('يمكنك اللعب الآن، لكن النجوم تحتاج اتصالاً بالإنترنت.', 'You can play, but stars need an internet connection.'), error: true);
    }
    if (mounted) setState(() {});
  }

  /// Sends the result once. Returns the stars won.
  Future<int> _finish() async {
    if (_finished) return 0;
    _finished = true;
    if (session == null) return 0;
    try {
      final r = Map<String, dynamic>.from(await Api.instance.rpc<Map>('finish_game',
          {'p_session': session, 'p_score': game.score, 'p_lines': game.lines}));
      _starsToday = asInt(r['stars_today']);
      return asInt(r['stars']);
    } catch (_) {
      return 0;
    }
  }

  Future<void> _gameOver() async {
    final won = await _finish();
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    final again = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: Image.asset('assets/welcome/ali_face.png', width: 84, height: 84),
        title: Text(won > 0 ? tr('أحسنت! ربحت $won ⭐', 'Well done! You won $won ⭐') : tr('انتهت اللعبة', 'Game over')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('النقاط: ${game.score}', 'Score: ${game.score}'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(tr('الصفوف: ${game.lines}', 'Lines: ${game.lines}')),
          const SizedBox(height: 8),
          Text(_starsToday >= dailyStars
              ? tr('جمعت كل نجوم اللعب لليوم. العب للمتعة، والنجوم تعود غداً!', 'You collected all of today\'s game stars. Play for fun — more stars tomorrow!')
              : tr('نجوم اللعب اليوم: $_starsToday من $dailyStars', 'Game stars today: $_starsToday of $dailyStars'),
              textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('خروج', 'Exit'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('العب مرة أخرى', 'Play again'))),
        ],
      ),
    );
    if (!mounted) return;
    if (again == true) {
      await _start();
    } else {
      Navigator.pop(context, true);
    }
  }

  Future<void> _leave() async {
    if (game.score > 0 && !_finished) await _finish();
    if (mounted) Navigator.pop(context, true);
  }

  // ---------------------------------------------------------------- dragging
  double _cell() {
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? 36 : box.size.width / kBoard;
  }

  /// The piece floats above the finger so the child can see where it goes.
  Offset _pieceOrigin(Piece p, double cell) =>
      _finger! - Offset(p.cols * cell / 2, p.rows * cell + cell * 1.2);

  Point<int>? _target(Piece p) {
    final box = _boardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || _finger == null) return null;
    final cell = box.size.width / kBoard;
    final local = box.globalToLocal(_pieceOrigin(p, cell));
    final pt = Point((local.dy / cell).round(), (local.dx / cell).round());
    return game.fits(p, pt.x, pt.y) ? pt : null;
  }

  void _dragStart(int i, Offset g) {
    if (game.tray[i] == null) return;
    setState(() {
      _dragging = i;
      _finger = g;
      _hover = _target(game.tray[i]!);
    });
  }

  void _dragMove(Offset g) {
    if (_dragging == null) return;
    setState(() {
      _finger = g;
      _hover = _target(game.tray[_dragging!]!);
    });
  }

  Future<void> _dragEnd() async {
    final i = _dragging;
    final h = _hover;
    setState(() {
      _dragging = null;
      _finger = null;
      _hover = null;
    });
    if (i == null || h == null) return;
    final before = game.lines;
    final cleared = game.place(i, h.x, h.y);
    if (cleared == null) return;
    HapticFeedback.lightImpact();
    if (cleared.isNotEmpty) {
      HapticFeedback.mediumImpact();
      setState(() => _flash = cleared.toSet());
      Future.delayed(const Duration(milliseconds: 260), () {
        if (mounted) setState(() => _flash = {});
      });
      final starsBefore = before ~/ perStar, starsNow = game.lines ~/ perStar;
      if (starsNow > starsBefore && _starsToday + starsNow <= dailyStars) {
        toast(context, tr('⭐ نجمة جديدة! تُضاف عند انتهاء اللعبة', '⭐ New star! It is added when the game ends'));
      }
    }
    setState(() {});
    if (game.over) await _gameOver();
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final cell = _cell();
    final towardsStar = perStar - (game.lines % perStar);
    final earnedNow = min(game.lines ~/ perStar, max(dailyStars - _starsToday, 0));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Brand.emeraldDark,
        appBar: AppBar(
          backgroundColor: Brand.emeraldDark,
          foregroundColor: Colors.white,
          title: Text(tr('مكعبات علي', 'Ali\'s Star Blocks')),
          leading: IconButton(icon: const BackButtonIcon(), tooltip: tr('خروج', 'Exit'), onPressed: _leave),
        ),
        body: SafeArea(
          child: Stack(key: _stackKey, children: [
            LayoutBuilder(builder: (context, box) {
              final size = min(box.maxWidth - 32, box.maxHeight * 0.62).clamp(220.0, 560.0).toDouble();
              return Column(children: [
                const SizedBox(height: 8),
                // score bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    _stat(tr('النقاط', 'Score'), '${game.score}'),
                    _stat(tr('الأفضل', 'Best'), '$best'),
                    _stat(tr('الصفوف', 'Lines'), '${game.lines}'),
                  ]),
                ),
                const SizedBox(height: 6),
                Text(
                  dailyStars == 0
                      ? tr('العب للمتعة!', 'Play for fun!')
                      : _starsToday + earnedNow >= dailyStars
                          ? tr('⭐ جمعت نجوم اليوم ($dailyStars من $dailyStars)', '⭐ Today\'s stars collected ($dailyStars of $dailyStars)')
                          : tr('⭐ ${_starsToday + earnedNow} من $dailyStars اليوم · نجمة بعد $towardsStar صفوف',
                              '⭐ ${_starsToday + earnedNow} of $dailyStars today · next star in $towardsStar lines'),
                  style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                // board
                Center(
                  child: Container(
                    key: _boardKey,
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A2F27),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Brand.gold.withValues(alpha: 0.6), width: 2),
                    ),
                    child: _boardGrid(size / kBoard),
                  ),
                ),
                const Spacer(),
                // tray
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  child: Row(children: [
                    for (var i = 0; i < 3; i++) Expanded(child: _trayPiece(i, size / kBoard)),
                  ]),
                ),
              ]);
            }),
            if (_dragging != null && _finger != null) _floating(game.tray[_dragging!]!, cell),
          ]),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: Column(children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _boardGrid(double cell) {
    final ghost = <int>{};
    if (_dragging != null && _hover != null) {
      for (final c in game.tray[_dragging!]!.cells) {
        ghost.add((_hover!.x + c.x) * kBoard + _hover!.y + c.y);
      }
    }
    return Stack(children: [
      for (var r = 0; r < kBoard; r++)
        for (var c = 0; c < kBoard; c++)
          Positioned(
            left: c * cell,
            top: r * cell,
            width: cell,
            height: cell,
            child: _flash.contains(r * kBoard + c)
                ? _block(Brand.gold, cell, glow: true)
                : game.at(r, c) != null
                    ? _block(kPieceColors[game.at(r, c)!], cell)
                    : ghost.contains(r * kBoard + c)
                        ? Opacity(opacity: 0.45, child: _block(kPieceColors[game.tray[_dragging!]!.color], cell))
                        : Container(
                            margin: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
          ),
    ]);
  }

  Widget _block(Color color, double cell, {bool glow = false}) => Container(
        margin: EdgeInsets.all(cell * 0.04),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, 0.35)!, color, Color.lerp(color, Colors.black, 0.2)!],
          ),
          borderRadius: BorderRadius.circular(cell * 0.16),
          boxShadow: glow ? [BoxShadow(color: Brand.gold.withValues(alpha: 0.9), blurRadius: 12)] : null,
        ),
      );

  Widget _pieceView(Piece p, double cell) => SizedBox(
        width: p.cols * cell,
        height: p.rows * cell,
        child: Stack(children: [
          for (final c in p.cells)
            Positioned(left: c.y * cell, top: c.x * cell, width: cell, height: cell, child: _block(kPieceColors[p.color], cell)),
        ]),
      );

  Widget _trayPiece(int i, double boardCell) {
    final p = game.tray[i];
    final fitsNow = p != null && game.fitsAnywhere(p);
    return SizedBox(
      height: boardCell * 0.55 * 5 + 8,
      // The GestureDetector must stay in the tree while its piece is being dragged:
      // removing it mid-drag drops the gesture, so the piece would freeze and never land.
      child: p == null
          ? const SizedBox()
          : Semantics(
              label: tr('قطعة ${i + 1}، اسحبها إلى اللوحة', 'Piece ${i + 1}, drag it onto the board'),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => _dragStart(i, d.globalPosition),
                onPanUpdate: (d) => _dragMove(d.globalPosition),
                onPanEnd: (_) => _dragEnd(),
                onPanCancel: _dragEnd,
                child: Center(
                  child: Opacity(
                    opacity: _dragging == i ? 0 : (fitsNow ? 1 : 0.35),
                    child: _pieceView(p, boardCell * 0.55),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _floating(Piece p, double cell) {
    final stack = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = _pieceOrigin(p, cell);
    final local = stack == null ? origin : stack.globalToLocal(origin);
    return Positioned(
      left: local.dx,
      top: local.dy,
      child: IgnorePointer(child: _pieceView(p, cell)),
    );
  }
}

/// The "Play with Ali" card on the child's home screen. Shows only for Premium families
/// when the parent has games switched on for this child.
class GamesCard extends StatefulWidget {
  const GamesCard({super.key, required this.childId, required this.onStarsChanged});
  final String childId;
  final Future<void> Function() onStarsChanged;
  @override
  State<GamesCard> createState() => _GamesCardState();
}

class _GamesCardState extends State<GamesCard> {
  Map<String, dynamic>? status;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await Api.instance.rpc<Map>('game_status', {'p_child': widget.childId});
      if (mounted) setState(() => status = Map<String, dynamic>.from(s));
    } catch (_) {}
  }

  Future<void> _open() async {
    final s = status;
    if (s == null) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StarBlocksScreen(childId: widget.childId, status: s)));
    await _load();
    await widget.onStarsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s == null || s['premium'] != true || s['enabled'] != true) return const SizedBox.shrink();
    final daily = asInt(s['daily_stars']), today = asInt(s['stars_today']);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: Brand.emeraldDark,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('play-games'),
          onTap: _open,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Image.asset('assets/welcome/ali_face.png', width: 64, height: 64),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('العب مع علي', 'Play with Ali'),
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  Text(
                    daily == 0
                        ? tr('مكعبات علي — العب للمتعة', 'Ali\'s Star Blocks — play for fun')
                        : today >= daily
                            ? tr('جمعت نجوم اللعب لليوم ⭐', 'Today\'s game stars collected ⭐')
                            : tr('اربح حتى ${daily - today} ⭐ اليوم', 'Win up to ${daily - today} ⭐ today'),
                    style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
              const Icon(Icons.sports_esports, color: Colors.white, size: 34),
            ]),
          ),
        ),
      ),
    );
  }
}
