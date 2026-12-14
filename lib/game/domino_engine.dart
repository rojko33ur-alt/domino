import '../models/analysis.dart';

class DominoMove {
  final DominoTile tile;
  final String side;
  final int newEnd;
  final double score;
  final String note;

  const DominoMove({
    required this.tile,
    required this.side,
    required this.newEnd,
    required this.score,
    required this.note,
  });
}

class DominoEngine {
  static List<DominoMove> legalMoves(
    List<DominoTile> hand, {
    int? leftEnd,
    int? rightEnd,
    DominoTile? required,
  }) {
    final moves = <DominoMove>[];
    final emptyBoard = leftEnd == null && rightEnd == null;

    for (final tile in hand) {
      if (required != null && tile != required) continue;
      if (emptyBoard) {
        moves.add(_move(hand, tile, 'right', tile.high));
        continue;
      }
      if (leftEnd != null && tile.matches(leftEnd)) {
        moves.add(_move(hand, tile, 'left',
            tile.a == leftEnd ? tile.b : tile.a));
      }
      if (rightEnd != null && tile.matches(rightEnd)) {
        moves.add(_move(hand, tile, 'right',
            tile.a == rightEnd ? tile.b : tile.a));
      }
    }

    moves.sort((a, b) => b.score.compareTo(a.score));
    return moves;
  }

  static DominoMove _move(
    List<DominoTile> hand,
    DominoTile tile,
    String side,
    int newEnd,
  ) {
    final remaining = _remainingPips(hand, tile);
    final score = tile.pips * 10.0 - remaining * 0.25 +
        (tile.isDouble ? 4.0 : 0.0);
    return DominoMove(
      tile: tile,
      side: side,
      newEnd: newEnd,
      score: score,
      note: 'تتركّز النقاط في اليد: $remaining',
    );
  }

  static DominoMove? best(
    List<DominoTile> hand, {
    int? leftEnd,
    int? rightEnd,
    DominoTile? required,
  }) {
    final moves = legalMoves(
      hand,
      leftEnd: leftEnd,
      rightEnd: rightEnd,
      required: required,
    );
    return moves.isEmpty ? null : moves.first;
  }

  static bool isPlayable(
    DominoTile tile,
    String side, {
    required List<DominoTile> hand,
    int? leftEnd,
    int? rightEnd,
    DominoTile? required,
  }) {
    return legalMoves(
      hand,
      leftEnd: leftEnd,
      rightEnd: rightEnd,
      required: required,
    ).any((move) =>
        move.tile == tile && (side == 'none' || move.side == side));
  }

  static int _remainingPips(List<DominoTile> hand, DominoTile played) {
    var total = 0;
    var removed = false;
    for (final tile in hand) {
      if (!removed && tile == played) {
        removed = true;
        continue;
      }
      total += tile.pips;
    }
    return total;
  }
}
