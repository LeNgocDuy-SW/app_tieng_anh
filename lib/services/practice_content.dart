import 'dart:math' as math;

class ListeningPassage {
  final String id;
  final String title;
  final String level;
  final List<String> sentences;
  final List<String> translations;
  const ListeningPassage(
    this.id,
    this.title,
    this.level,
    this.sentences,
    this.translations,
  );
}

class VocabularyQuestion {
  final String prompt;
  final List<String> options;
  final int answer;
  final String level;
  const VocabularyQuestion(this.prompt, this.options, this.answer, this.level);
}

enum WordDifference { correct, missing, extra, changed }

class ComparedWord {
  final String expected;
  final String actual;
  final WordDifference difference;
  const ComparedWord(this.expected, this.actual, this.difference);
}

class DictationComparison {
  final List<ComparedWord> words;
  final int score;
  const DictationComparison(this.words, this.score);
  bool get isExact =>
      words.isNotEmpty &&
      words.every((w) => w.difference == WordDifference.correct);
  List<String> get missing => words
      .where((w) => w.difference == WordDifference.missing)
      .map((w) => w.expected)
      .toList();
  List<String> get extra => words
      .where((w) => w.difference == WordDifference.extra)
      .map((w) => w.actual)
      .toList();
}

class PracticeContent {
  static const passages = <ListeningPassage>[
    ListeningPassage(
      'a1_cafe',
      'Một buổi ở quán cà phê',
      'A1',
      [
        'I would like a cup of tea.',
        'Can I have some water please?',
        'The cafe opens at eight every morning.',
      ],
      [
        'Tôi muốn một tách trà.',
        'Cho tôi một ít nước được không?',
        'Quán mở lúc tám giờ mỗi sáng.',
      ],
    ),
    ListeningPassage(
      'a1_home',
      'Một ngày quen thuộc',
      'A1',
      [
        'My sister works in a small shop.',
        'We have dinner together at seven.',
        'I read a book before I go to bed.',
      ],
      [
        'Chị gái tôi làm trong một cửa hàng nhỏ.',
        'Chúng tôi ăn tối cùng nhau lúc bảy giờ.',
        'Tôi đọc sách trước khi đi ngủ.',
      ],
    ),
    ListeningPassage(
      'a2_station',
      'Ở nhà ga',
      'A2',
      [
        'The next train leaves from platform three.',
        'Could you tell me where to buy a ticket?',
        'I need to change trains before I reach the airport.',
      ],
      [
        'Chuyến tàu tiếp theo khởi hành từ sân ga số ba.',
        'Bạn chỉ giúp tôi nơi mua vé được không?',
        'Tôi cần đổi tàu trước khi tới sân bay.',
      ],
    ),
    ListeningPassage(
      'a2_plans',
      'Đổi lịch hẹn',
      'A2',
      [
        'I am sorry but I cannot come on Friday.',
        'Would you like to meet at the weekend instead?',
        'We could go for a walk if the weather is nice.',
      ],
      [
        'Tôi xin lỗi nhưng thứ Sáu tôi không đến được.',
        'Thay vào đó bạn muốn gặp vào cuối tuần không?',
        'Chúng ta có thể đi dạo nếu trời đẹp.',
      ],
    ),
    ListeningPassage(
      'b1_team',
      'Cùng làm việc',
      'B1',
      [
        'We should discuss the main issue before making a decision.',
        'Although the deadline is close we still have time to improve it.',
        'Could you send me a brief summary after the meeting?',
      ],
      [
        'Chúng ta nên bàn vấn đề chính trước khi quyết định.',
        'Dù hạn chót đã gần, chúng ta vẫn còn thời gian cải thiện.',
        'Bạn gửi tôi bản tóm tắt ngắn sau cuộc họp được không?',
      ],
    ),
    ListeningPassage(
      'b1_travel',
      'Khi kế hoạch thay đổi',
      'B1',
      [
        'Our flight was delayed because of the heavy rain.',
        'The receptionist offered us a room with a better view.',
        'If I had more time I would explore the old town.',
      ],
      [
        'Chuyến bay bị hoãn vì mưa lớn.',
        'Lễ tân đề nghị phòng có tầm nhìn đẹp hơn.',
        'Nếu có thêm thời gian, tôi sẽ khám phá phố cổ.',
      ],
    ),
    ListeningPassage(
      'b2_project',
      'Thảo luận một đề xuất',
      'B2',
      [
        'The proposal sounds promising but we need to consider its long term impact.',
        'Had we identified the risks earlier we could have avoided the delay.',
        'I would appreciate it if you could clarify the assumptions behind these figures.',
      ],
      [
        'Đề xuất có triển vọng nhưng cần cân nhắc tác động dài hạn.',
        'Nếu phát hiện rủi ro sớm hơn, chúng ta đã có thể tránh chậm trễ.',
        'Tôi mong bạn làm rõ các giả định đằng sau những số liệu này.',
      ],
    ),
    ListeningPassage(
      'b2_city',
      'Thay đổi trong thành phố',
      'B2',
      [
        'Despite the initial criticism the new transport policy has reduced traffic.',
        'Residents are encouraged to provide feedback before the final decision is made.',
        'The benefits are likely to outweigh the costs provided that funding remains stable.',
      ],
      [
        'Dù ban đầu bị chỉ trích, chính sách giao thông mới đã giảm ùn tắc.',
        'Người dân được khuyến khích góp ý trước quyết định cuối cùng.',
        'Lợi ích có thể vượt chi phí nếu nguồn tài trợ ổn định.',
      ],
    ),
  ];

  static const vocabularyForms = <List<VocabularyQuestion>>[
    [
      VocabularyQuestion(
        'Chọn từ chỉ “bữa sáng”.',
        ['breakfast', 'dinner', 'kitchen', 'hungry'],
        0,
        'A1',
      ),
      VocabularyQuestion(
        'She ___ to school every day.',
        ['going', 'goes', 'go', 'gone'],
        1,
        'A1',
      ),
      VocabularyQuestion(
        '“Borrow” trong “Can I borrow your pen?” có nghĩa là gì?',
        ['Mua', 'Cho mượn', 'Mượn', 'Đánh mất'],
        2,
        'A2',
      ),
      VocabularyQuestion(
        'We ___ a film last night.',
        ['see', 'seen', 'seeing', 'watched'],
        3,
        'A2',
      ),
      VocabularyQuestion(
        '“Reliable” gần nghĩa nhất với từ nào?',
        ['Đắt đỏ', 'Đáng tin cậy', 'Ngắn gọn', 'Bất ngờ'],
        1,
        'B1',
      ),
      VocabularyQuestion(
        'If it rains tomorrow, we ___ at home.',
        ['stayed', 'would stayed', 'will stay', 'have stay'],
        2,
        'B1',
      ),
      VocabularyQuestion(
        '“A feasible solution” là một giải pháp như thế nào?',
        ['Khả thi', 'Tạm thời', 'Có hại', 'Bắt buộc'],
        0,
        'B2',
      ),
      VocabularyQuestion(
        'The report, ___ findings surprised us, was published yesterday.',
        ['which', 'who', 'that', 'whose'],
        3,
        'B2',
      ),
    ],
    [
      VocabularyQuestion(
        'Chọn từ chỉ “người hàng xóm”.',
        ['teacher', 'neighbour', 'driver', 'visitor'],
        1,
        'A1',
      ),
      VocabularyQuestion(
        'There ___ two books on the desk.',
        ['is', 'was', 'are', 'be'],
        2,
        'A1',
      ),
      VocabularyQuestion(
        '“Crowded” trong “The bus is crowded” có nghĩa là gì?',
        ['Trống vắng', 'Đúng giờ', 'Rẻ', 'Đông đúc'],
        3,
        'A2',
      ),
      VocabularyQuestion(
        'I have lived here ___ three years.',
        ['for', 'since', 'during', 'until'],
        0,
        'A2',
      ),
      VocabularyQuestion(
        '“Postpone the meeting” có nghĩa là gì?',
        [
          'Bắt đầu cuộc họp',
          'Hủy hẳn cuộc họp',
          'Hoãn cuộc họp',
          'Ghi lại cuộc họp',
        ],
        2,
        'B1',
      ),
      VocabularyQuestion(
        'This is the best meal I ___ ever had.',
        ['am', 'have', 'will', 'did'],
        1,
        'B1',
      ),
      VocabularyQuestion(
        '“A substantial improvement” là sự cải thiện như thế nào?',
        ['Không chắc chắn', 'Rất nhỏ', 'Tạm thời', 'Đáng kể'],
        3,
        'B2',
      ),
      VocabularyQuestion(
        'If I had known, I ___ you earlier.',
        ['would have called', 'will call', 'would call', 'had call'],
        0,
        'B2',
      ),
    ],
  ];

  static ListeningPassage passageFor(String level, {int variant = 0}) {
    final choices = passages.where((p) => p.level == level).toList();
    final pool = choices.isEmpty
        ? passages.where((p) => p.level == 'A2').toList()
        : choices;
    return pool[variant.abs() % pool.length];
  }

  /// Each assessment spans levels rather than inferring B2 from easy exercises.
  static List<String> assessmentListening(int form) => [
    passageFor('A1', variant: form).sentences[1],
    passageFor('A2', variant: form).sentences[2],
    passageFor('B2', variant: form).sentences[0],
  ];
  static String assessmentSpeaking(int form) => form.isEven
      ? 'I would like to change my booking because my flight has been delayed.'
      : 'Could you recommend a quiet place where we can discuss the project?';

  static List<String> tokens(String text) => text
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll('-', ' ')
      .replaceAll(RegExp(r"[^a-z0-9'\s]"), '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  /// Levenshtein alignment: repeated words and word order both affect the result.
  static DictationComparison compare(String expected, String actual) {
    final target = tokens(expected);
    final typed = tokens(actual);
    if (target.isEmpty) return const DictationComparison([], 0);
    final rows = List.generate(
      target.length + 1,
      (_) => List.filled(typed.length + 1, 0),
    );
    for (var i = 0; i <= target.length; i++) {
      rows[i][0] = i;
    }
    for (var j = 0; j <= typed.length; j++) {
      rows[0][j] = j;
    }
    for (var i = 1; i <= target.length; i++) {
      for (var j = 1; j <= typed.length; j++) {
        rows[i][j] = math.min(
          rows[i - 1][j] + 1,
          math.min(
            rows[i][j - 1] + 1,
            rows[i - 1][j - 1] + (target[i - 1] == typed[j - 1] ? 0 : 1),
          ),
        );
      }
    }
    var i = target.length;
    var j = typed.length;
    final aligned = <ComparedWord>[];
    while (i > 0 || j > 0) {
      if (i > 0 &&
          j > 0 &&
          rows[i][j] ==
              rows[i - 1][j - 1] + (target[i - 1] == typed[j - 1] ? 0 : 1)) {
        aligned.add(
          ComparedWord(
            target[i - 1],
            typed[j - 1],
            target[i - 1] == typed[j - 1]
                ? WordDifference.correct
                : WordDifference.changed,
          ),
        );
        i--;
        j--;
      } else if (i > 0 && rows[i][j] == rows[i - 1][j] + 1) {
        aligned.add(ComparedWord(target[i - 1], '', WordDifference.missing));
        i--;
      } else {
        aligned.add(ComparedWord('', typed[j - 1], WordDifference.extra));
        j--;
      }
    }
    return DictationComparison(
      aligned.reversed.toList(),
      ((1 - rows[target.length][typed.length] / target.length) * 100)
          .round()
          .clamp(0, 100),
    );
  }
}
