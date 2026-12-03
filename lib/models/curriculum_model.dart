import 'vocab_word.dart';

class RoleplayScenarioModel {
  final String scenarioTitle;
  final String aiRole;
  final String aiOpeningMessage;
  final List<String> missionWords;
  final List<String> suggestedHints;

  RoleplayScenarioModel({
    required this.scenarioTitle,
    required this.aiRole,
    required this.aiOpeningMessage,
    required this.missionWords,
    required this.suggestedHints,
  });

  Map<String, dynamic> toJson() => {
        'scenario_title': scenarioTitle,
        'ai_role': aiRole,
        'ai_opening_message': aiOpeningMessage,
        'mission_words': missionWords,
        'suggested_hints': suggestedHints,
      };

  factory RoleplayScenarioModel.fromJson(Map<String, dynamic> json) {
    return RoleplayScenarioModel(
      scenarioTitle: json['scenario_title']?.toString() ?? 'General Conversation',
      aiRole: json['ai_role']?.toString() ?? 'Capy Buddy',
      aiOpeningMessage: json['ai_opening_message']?.toString() ?? 'Hello! How can I help you today?',
      missionWords: (json['mission_words'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      suggestedHints: (json['suggested_hints'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
    );
  }
}

class PronunciationSentenceTarget {
  final String sentence;
  final String ipa;
  final String translation;
  final String tip;

  PronunciationSentenceTarget({
    required this.sentence,
    required this.ipa,
    required this.translation,
    required this.tip,
  });

  Map<String, dynamic> toJson() => {
        'sentence': sentence,
        'ipa': ipa,
        'translation': translation,
        'tip': tip,
      };

  factory PronunciationSentenceTarget.fromJson(Map<String, dynamic> json) {
    return PronunciationSentenceTarget(
      sentence: json['sentence']?.toString() ?? '',
      ipa: json['ipa']?.toString() ?? '',
      translation: json['translation']?.toString() ?? '',
      tip: json['tip']?.toString() ?? '',
    );
  }
}

class CurriculumNode {
  final String id;
  final String title;
  final String type; // 'lesson', 'chest', 'checkpoint'
  final bool isCompleted;
  final bool isActive;
  final List<VocabWord> vocabList;
  final List<PronunciationSentenceTarget> pronunciationSentences;
  final RoleplayScenarioModel? roleplayScenario;

  CurriculumNode({
    required this.id,
    required this.title,
    this.type = 'lesson',
    this.isCompleted = false,
    this.isActive = false,
    this.vocabList = const [],
    this.pronunciationSentences = const [],
    this.roleplayScenario,
  });

  CurriculumNode copyWith({
    String? id,
    String? title,
    String? type,
    bool? isCompleted,
    bool? isActive,
    List<VocabWord>? vocabList,
    List<PronunciationSentenceTarget>? pronunciationSentences,
    RoleplayScenarioModel? roleplayScenario,
  }) {
    return CurriculumNode(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      isCompleted: isCompleted ?? this.isCompleted,
      isActive: isActive ?? this.isActive,
      vocabList: vocabList ?? this.vocabList,
      pronunciationSentences: pronunciationSentences ?? this.pronunciationSentences,
      roleplayScenario: roleplayScenario ?? this.roleplayScenario,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'type': type,
        'is_completed': isCompleted,
        'is_active': isActive,
        'vocab_list': vocabList
            .map((v) => {
                  'id': v.id,
                  'word': v.word,
                  'part_of_speech': v.partOfSpeech,
                  'ipa': v.ipa,
                  'meaning': v.meaning,
                  'example_sentence': v.exampleSentence,
                  'example_translation': v.exampleTranslation,
                  'difficulty_level': v.difficultyLevel,
                })
            .toList(),
        'pronunciation_sentences': pronunciationSentences.map((p) => p.toJson()).toList(),
        'roleplay_scenario': roleplayScenario?.toJson(),
      };

  factory CurriculumNode.fromJson(Map<String, dynamic> json) {
    final rawVocab = json['vocab_list'] as List<dynamic>? ?? [];
    final parsedVocab = <VocabWord>[];
    for (final v in rawVocab) {
      if (v is Map<String, dynamic>) {
        parsedVocab.add(VocabWord(
          id: v['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
          word: v['word']?.toString() ?? '',
          partOfSpeech: v['part_of_speech']?.toString() ?? 'noun',
          ipa: v['ipa']?.toString() ?? '',
          meaning: v['meaning']?.toString() ?? '',
          exampleSentence: v['example_sentence']?.toString() ?? '',
          exampleTranslation: v['example_translation']?.toString() ?? '',
          difficultyLevel: v['difficulty_level']?.toString() ?? 'Good',
        ));
      }
    }

    final rawPronun = json['pronunciation_sentences'] as List<dynamic>? ?? [];
    final parsedPronun = <PronunciationSentenceTarget>[];
    for (final p in rawPronun) {
      if (p is Map<String, dynamic>) {
        parsedPronun.add(PronunciationSentenceTarget.fromJson(p));
      }
    }

    RoleplayScenarioModel? roleplay;
    if (json['roleplay_scenario'] is Map<String, dynamic>) {
      roleplay = RoleplayScenarioModel.fromJson(json['roleplay_scenario'] as Map<String, dynamic>);
    }

    return CurriculumNode(
      id: json['id']?.toString() ?? 'L1',
      title: json['title']?.toString() ?? 'Lesson',
      type: json['type']?.toString() ?? 'lesson',
      isCompleted: json['is_completed'] == true,
      isActive: json['is_active'] == true,
      vocabList: parsedVocab,
      pronunciationSentences: parsedPronun,
      roleplayScenario: roleplay,
    );
  }
}

class CurriculumUnit {
  final String id;
  final int unitNumber;
  final String title;
  final String description;
  final String icon;
  final String colorTheme; // 'green', 'blue', 'orange', 'purple', 'teal'
  final List<CurriculumNode> nodes;

  CurriculumUnit({
    required this.id,
    required this.unitNumber,
    required this.title,
    required this.description,
    this.icon = 'menu_book',
    this.colorTheme = 'green',
    required this.nodes,
  });

  CurriculumUnit copyWith({
    String? id,
    int? unitNumber,
    String? title,
    String? description,
    String? icon,
    String? colorTheme,
    List<CurriculumNode>? nodes,
  }) {
    return CurriculumUnit(
      id: id ?? this.id,
      unitNumber: unitNumber ?? this.unitNumber,
      title: title ?? this.title,
      description: description ?? this.description,
      icon: icon ?? this.icon,
      colorTheme: colorTheme ?? this.colorTheme,
      nodes: nodes ?? this.nodes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'unit_number': unitNumber,
        'title': title,
        'description': description,
        'icon': icon,
        'color_theme': colorTheme,
        'nodes': nodes.map((n) => n.toJson()).toList(),
      };

  factory CurriculumUnit.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'] as List<dynamic>? ?? [];
    final parsedNodes = <CurriculumNode>[];
    for (final n in rawNodes) {
      if (n is Map<String, dynamic>) {
        parsedNodes.add(CurriculumNode.fromJson(n));
      }
    }

    return CurriculumUnit(
      id: json['id']?.toString() ?? 'U1',
      unitNumber: int.tryParse(json['unit_number']?.toString() ?? '1') ?? 1,
      title: json['title']?.toString() ?? 'Unit 1',
      description: json['description']?.toString() ?? '',
      icon: json['icon']?.toString() ?? 'menu_book',
      colorTheme: json['color_theme']?.toString() ?? 'green',
      nodes: parsedNodes,
    );
  }
}

class CurriculumModel {
  final String curriculumTitle;
  final String userGoal;
  final String level;
  final int dailyMinutes;
  final List<CurriculumUnit> units;

  CurriculumModel({
    required this.curriculumTitle,
    required this.userGoal,
    required this.level,
    required this.dailyMinutes,
    required this.units,
  });

  CurriculumModel copyWith({
    String? curriculumTitle,
    String? userGoal,
    String? level,
    int? dailyMinutes,
    List<CurriculumUnit>? units,
  }) {
    return CurriculumModel(
      curriculumTitle: curriculumTitle ?? this.curriculumTitle,
      userGoal: userGoal ?? this.userGoal,
      level: level ?? this.level,
      dailyMinutes: dailyMinutes ?? this.dailyMinutes,
      units: units ?? this.units,
    );
  }

  Map<String, dynamic> toJson() => {
        'curriculum_title': curriculumTitle,
        'user_goal': userGoal,
        'level': level,
        'daily_minutes': dailyMinutes,
        'units': units.map((u) => u.toJson()).toList(),
      };

  factory CurriculumModel.fromJson(Map<String, dynamic> json) {
    final rawUnits = json['units'] as List<dynamic>? ?? [];
    final parsedUnits = <CurriculumUnit>[];
    for (final u in rawUnits) {
      if (u is Map<String, dynamic>) {
        parsedUnits.add(CurriculumUnit.fromJson(u));
      }
    }

    return CurriculumModel(
      curriculumTitle: json['curriculum_title']?.toString() ?? 'Lộ trình Cá nhân hóa',
      userGoal: json['user_goal']?.toString() ?? 'Giao tiếp phản xạ',
      level: json['level']?.toString() ?? 'B1',
      dailyMinutes: int.tryParse(json['daily_minutes']?.toString() ?? '15') ?? 15,
      units: parsedUnits,
    );
  }
}
