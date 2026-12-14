class DominoTile {
  final int a;
  final int b;

  const DominoTile(this.a, this.b);

  factory DominoTile.fromJson(Map<String, dynamic> json) {
    return DominoTile(_asInt(json['a']) ?? 0, _asInt(json['b']) ?? 0).sorted;
  }

  Map<String, dynamic> toJson() => {'a': a, 'b': b};

  int get low => a <= b ? a : b;

  int get high => a <= b ? b : a;

  String get label => '$low-$high';

  bool matches(int value) => a == value || b == value;

  bool get isDouble => a == b;

  int get pips => a + b;

  DominoTile get sorted => DominoTile(low, high);

  @override
  bool operator ==(Object other) =>
      other is DominoTile && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);

  @override
  String toString() => label;

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static List<DominoTile> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final tiles = <DominoTile>[];
    for (final item in raw) {
      if (item is Map) {
        tiles.add(DominoTile.fromJson(Map<String, dynamic>.from(item)));
      } else if (item is List && item.length >= 2) {
        final first = _asInt(item[0]);
        final second = _asInt(item[1]);
        if (first != null && second != null) {
          tiles.add(DominoTile(first, second).sorted);
        }
      } else if (item is String) {
        final parts = item.split(RegExp(r'[-–—,\s]+'));
        if (parts.length >= 2) {
          final first = int.tryParse(parts[0]);
          final second = int.tryParse(parts[1]);
          if (first != null && second != null) {
            tiles.add(DominoTile(first, second).sorted);
          }
        }
      }
    }
    return tiles;
  }

  static final List<DominoTile> fullSet = <DominoTile>[
    for (int i = 0; i <= 6; i++)
      for (int j = i; j <= 6; j++) DominoTile(i, j),
  ];
}

class AnalysisResult {
  final List<DominoTile> myHand;
  final DominoTile? recommended;
  final String side;
  final String reason;
  final double confidence;
  final List<DominoTile> alternatives;
  final int? leftEnd;
  final int? rightEnd;
  final DominoTile? requiredTile;
  final String source;
  final DateTime createdAt;
  final String rawText;
  final String validationNote;
  final DominoTile? engineBest;

  const AnalysisResult({
    required this.myHand,
    required this.recommended,
    required this.side,
    required this.reason,
    required this.confidence,
    required this.alternatives,
    required this.leftEnd,
    required this.rightEnd,
    required this.requiredTile,
    required this.source,
    required this.createdAt,
    required this.rawText,
    this.validationNote = '',
    this.engineBest,
  });

  factory AnalysisResult.fromGemini(
    Map<String, dynamic> json, {
    required String source,
    required String rawText,
    DateTime? createdAt,
  }) {
    final recommendation = json['recommendation'];
    DominoTile? recommended;
    String side = 'none';
    String reason = '';

    if (recommendation is Map) {
      final map = Map<String, dynamic>.from(recommendation);
      final tileRaw = map['tile'];
      recommended = tileRaw is Map
          ? DominoTile.fromJson(Map<String, dynamic>.from(tileRaw))
          : DominoTile.parseList([tileRaw]).firstOrNull;
      final position = map['position'] ?? map['side'];
      if (position is String) side = _normalizeSide(position);
      final why = map['reason'] ?? map['explanation'];
      if (why is String) reason = why;
    } else if (recommendation is List && recommendation.isNotEmpty) {
      recommended = DominoTile.parseList([recommendation.first]).firstOrNull;
    }

    final alternativesRaw = json['alternatives'];
    final alternatives = DominoTile.parseList(alternativesRaw);

    final confidenceRaw = json['confidence'];
    final double confidence = confidenceRaw is num
        ? confidenceRaw.toDouble().clamp(0.0, 1.0).toDouble()
        : (confidenceRaw is String
            ? (double.tryParse(confidenceRaw) ?? 0.5).clamp(0.0, 1.0).toDouble()
            : 0.5);

    return AnalysisResult(
      myHand: DominoTile.parseList(json['my_hand'] ?? json['hand']),
      recommended: recommended,
      side: side,
      reason: reason.isEmpty ? 'لم يذكر النموذج سببًا واضحًا.' : reason,
      confidence: confidence,
      alternatives: alternatives,
      leftEnd: _asInt(json['left_end'] ?? json['leftEnd']),
      rightEnd: _asInt(json['right_end'] ?? json['rightEnd']),
      requiredTile: json['required_tile'] is Map
          ? DominoTile.fromJson(Map<String, dynamic>.from(json['required_tile'] as Map))
          : null,
      source: source,
      createdAt: createdAt ?? DateTime.now(),
      rawText: rawText,
    );
  }

  AnalysisResult copyWith({
    DominoTile? recommended,
    String? side,
    String? reason,
    String? validationNote,
    DominoTile? engineBest,
  }) {
    return AnalysisResult(
      myHand: myHand,
      recommended: recommended ?? this.recommended,
      side: side ?? this.side,
      reason: reason ?? this.reason,
      confidence: confidence,
      alternatives: alternatives,
      leftEnd: leftEnd,
      rightEnd: rightEnd,
      requiredTile: requiredTile,
      source: source,
      createdAt: createdAt,
      rawText: rawText,
      validationNote: validationNote ?? this.validationNote,
      engineBest: engineBest ?? this.engineBest,
    );
  }

  String get handSummary =>
      myHand.isEmpty ? 'بدون يد' : myHand.map((tile) => tile.label).join('، ');

  String get recommendationSummary {
    if (recommended == null) return 'لا توجد توصية';
    final sideText = switch (side) {
      'left' => 'على اليسار',
      'right' => 'على اليمين',
      _ => '',
    };
    return sideText.isEmpty
        ? recommended!.label
        : '${recommended!.label} $sideText';
  }

  static int? _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String _normalizeSide(String value) {
    final normalized = value.toLowerCase().trim();
    if (normalized.contains('left') || normalized.contains('يس')) return 'left';
    if (normalized.contains('right') || normalized.contains('يمين')) return 'right';
    return 'none';
  }
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
