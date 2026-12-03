class CommunicationChallenge {
  final String id;
  final String title;
  final String brief;
  final String role;
  final String opening;
  final String facts;
  final Map<String, String> criteria;

  const CommunicationChallenge({
    required this.id,
    required this.title,
    required this.brief,
    required this.role,
    required this.opening,
    required this.facts,
    required this.criteria,
  });

  String get scenario =>
      '$role. Learner task: $brief. Fixed practice facts: $facts. Stay in character. This is only language practice; never make actual reservations or purchases.';

  static const all = <CommunicationChallenge>[
    CommunicationChallenge(
      id: 'hotel',
      title: 'Đặt phòng đúng ngân sách',
      brief: 'Đặt phòng 2 đêm, tối đa 100 USD/đêm và có bữa sáng.',
      role: 'Hotel receptionist',
      opening:
          'Welcome! Our deluxe room is 130 dollars per night. What kind of stay are you looking for?',
      facts:
          'Deluxe: 130 USD/night. Standard: 95 USD/night, breakfast included. Both available for two nights. Start with Deluxe, reveal the cheaper option when asked about alternatives or budget.',
      criteria: {
        'budget': 'Trao đổi ngân sách hoặc xác nhận giá 95 USD',
        'breakfast': 'Hỏi hoặc xác nhận bữa sáng đi kèm',
        'booking': 'Chọn phòng Standard cho 2 đêm',
      },
    ),
    CommunicationChallenge(
      id: 'restaurant',
      title: 'Gọi món theo yêu cầu',
      brief:
          'Trong tình huống giả lập: báo dị ứng hạt, hỏi cách chế biến và gọi món tối đa 15 USD.',
      role: 'Restaurant server',
      opening:
          'Hello! Our soup is 7 dollars and the vegetarian pasta is 12. Do you have any dietary requirements?',
      facts:
          'Soup: 7 USD, peanut garnish. Vegetarian pasta: 12 USD, contains nuts. Grilled chicken: 14 USD; can be prepared without nuts in a separate pan if requested. State only these practice facts; do not give real medical guarantees.',
      criteria: {
        'allergy': 'Nói rõ dị ứng hạt hoặc đậu phộng',
        'preparation': 'Hỏi thành phần và yêu cầu chế biến riêng',
        'order': 'Chọn gà nướng 14 USD, trong ngân sách',
      },
    ),
    CommunicationChallenge(
      id: 'train',
      title: 'Đến cuộc hẹn đúng giờ',
      brief: 'Mua 1 vé một chiều, đến trước 9:00 và giá không quá 30 USD.',
      role: 'Train ticket clerk',
      opening:
          'Good morning! What time do you need to arrive, and what is your budget?',
      facts:
          '08:10 service arrives 08:55, 25 USD. 08:30 service arrives 09:15, 18 USD. 08:05 express arrives 08:40, 35 USD. These are the only available services.',
      criteria: {
        'arrival': 'Nêu giờ đến trước 9:00 hoặc kiểm tra 8:55',
        'budget': 'Nêu giới hạn 30 USD hoặc xác nhận giá 25 USD',
        'ticket': 'Chọn 1 vé một chiều chuyến 8:10',
      },
    ),
  ];

  static CommunicationChallenge byId(String id) =>
      all.firstWhere((item) => item.id == id);
}

class ChallengeCriterionResult {
  final String id;
  final bool achieved;
  final String evidence;
  final String feedback;
  const ChallengeCriterionResult({
    required this.id,
    required this.achieved,
    required this.evidence,
    required this.feedback,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'achieved': achieved,
    'evidence': evidence,
    'feedback': feedback,
  };
}

class ChallengeEvaluation {
  final String challengeId;
  final List<ChallengeCriterionResult> criteria;
  final String summary;
  final List<String> nextTry;
  const ChallengeEvaluation({
    required this.challengeId,
    required this.criteria,
    required this.summary,
    required this.nextTry,
  });
  int get score =>
      (criteria.where((item) => item.achieved).length * 100 / criteria.length)
          .round();
  bool get success => criteria.every((item) => item.achieved);

  factory ChallengeEvaluation.fromJson(
    Map<String, dynamic> json, {
    required String challengeId,
    List<Map<String, String>>? history,
  }) {
    final challenge = CommunicationChallenge.byId(challengeId);
    if (json['challenge_id'] != null && json['challenge_id'] != challengeId) {
      throw const FormatException('Evaluation belongs to another challenge');
    }
    final raw = json['criteria'];
    if (json['is_demo'] == true ||
        raw is! List ||
        json['summary'] is! String ||
        (json['summary'] as String).trim().isEmpty ||
        json['next_try'] is! List) {
      throw const FormatException('Incomplete challenge evaluation');
    }
    String normalize(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final results = <ChallengeCriterionResult>[];
    for (final row in raw) {
      if (row is! Map ||
          row['id'] is! String ||
          row['achieved'] is! bool ||
          row['evidence'] is! String ||
          row['feedback'] is! String ||
          (row['feedback'] as String).trim().isEmpty) {
        throw const FormatException('Invalid criterion');
      }
      final evidence = (row['evidence'] as String).trim();
      if (row['achieved'] == true &&
          (evidence.isEmpty ||
              (history != null &&
                  !history.any(
                    (turn) =>
                        turn['role'] == 'user' &&
                        normalize(
                          turn['content']!,
                        ).contains(normalize(evidence)),
                  )))) {
        throw const FormatException('Unsupported learner evidence');
      }
      results.add(
        ChallengeCriterionResult(
          id: row['id'],
          achieved: row['achieved'],
          evidence: evidence,
          feedback: (row['feedback'] as String).trim(),
        ),
      );
    }
    final ids = results.map((row) => row.id).toSet();
    if (results.length != challenge.criteria.length ||
        ids.length != challenge.criteria.length ||
        !ids.containsAll(challenge.criteria.keys)) {
      throw const FormatException('Missing rubric criteria');
    }
    final nextTry = (json['next_try'] as List)
        .whereType<String>()
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
    if (nextTry.isEmpty || nextTry.length > 3)
      throw const FormatException('Missing practice suggestions');
    return ChallengeEvaluation(
      challengeId: challengeId,
      criteria: results,
      summary: (json['summary'] as String).trim(),
      nextTry: nextTry,
    );
  }

  Map<String, dynamic> toJson() => {
    'challenge_id': challengeId,
    'criteria': criteria.map((item) => item.toJson()).toList(),
    'summary': summary,
    'next_try': nextTry,
    'is_demo': false,
  };
}

class ChallengeAttempt {
  final String id;
  final DateTime completedAt;
  final ChallengeEvaluation evaluation;
  final List<Map<String, String>> history;
  const ChallengeAttempt({
    required this.id,
    required this.completedAt,
    required this.evaluation,
    required this.history,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'completed_at': completedAt.toIso8601String(),
    'evaluation': evaluation.toJson(),
    'history': history,
  };
  factory ChallengeAttempt.fromJson(Map<String, dynamic> json) {
    final history = (json['history'] as List)
        .map((row) => Map<String, String>.from(row as Map))
        .toList();
    final evaluation = Map<String, dynamic>.from(json['evaluation'] as Map);
    return ChallengeAttempt(
      id: json['id'] as String,
      completedAt: DateTime.parse(json['completed_at'] as String),
      evaluation: ChallengeEvaluation.fromJson(
        evaluation,
        challengeId: evaluation['challenge_id'] as String,
        history: history,
      ),
      history: history,
    );
  }
}
