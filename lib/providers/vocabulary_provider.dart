import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/curriculum_model.dart';
import '../models/vocab_word.dart';
import '../services/auth_service.dart';
import '../services/dictionary_service.dart';
import '../services/gemini_service.dart';
import '../services/spaced_repetition_service.dart';
import 'curriculum_provider.dart';
import 'learning_progress_provider.dart';
import 'user_stats_provider.dart';

class VocabularyState {
  final List<VocabWord> words;
  final int currentIndex;
  final bool isReviewCompleted;
  final int activePackIndex;
  final Set<int> completedPackIndices;
  final bool isGeneratingNewPack;
  final bool isLoading;
  final String? storageError;

  VocabularyState({
    required this.words,
    this.currentIndex = 0,
    this.isReviewCompleted = false,
    this.activePackIndex = 0,
    this.completedPackIndices = const {},
    this.isGeneratingNewPack = false,
    this.isLoading = false,
    this.storageError,
  });

  static const int packSize = 5;

  int get packCount => words.isEmpty ? 0 : (words.length / packSize).ceil();

  List<VocabWord> get dueWords => dueAt(DateTime.now());

  List<VocabWord> dueAt(DateTime now) {
    final due = words
        .where((word) => !word.nextReviewDate.isAfter(now))
        .toList();
    due.sort((a, b) {
      final date = a.nextReviewDate.compareTo(b.nextReviewDate);
      return date != 0 ? date : a.word.compareTo(b.word);
    });
    return due;
  }

  List<VocabWord> wordsForPack(int packIndex) {
    if (words.isEmpty || packIndex < 0 || packIndex >= packCount) {
      return const [];
    }
    final start = packIndex * packSize;
    final end = (start + packSize).clamp(0, words.length);
    return words.sublist(start, end);
  }

  VocabularyState copyWith({
    List<VocabWord>? words,
    int? currentIndex,
    bool? isReviewCompleted,
    int? activePackIndex,
    Set<int>? completedPackIndices,
    bool? isGeneratingNewPack,
    bool? isLoading,
    String? storageError,
    bool clearStorageError = false,
  }) {
    return VocabularyState(
      words: words ?? this.words,
      currentIndex: currentIndex ?? this.currentIndex,
      isReviewCompleted: isReviewCompleted ?? this.isReviewCompleted,
      activePackIndex: activePackIndex ?? this.activePackIndex,
      completedPackIndices: completedPackIndices ?? this.completedPackIndices,
      isGeneratingNewPack: isGeneratingNewPack ?? this.isGeneratingNewPack,
      isLoading: isLoading ?? this.isLoading,
      storageError: clearStorageError
          ? null
          : storageError ?? this.storageError,
    );
  }
}

class VocabularyNotifier extends Notifier<VocabularyState> {
  static const String _keyCompletedPacks = 'vocab_completed_packs';
  static const String _keyExtraWords = 'vocab_extra_words';
  static const String _keySchedule = 'vocab_review_schedule_v1';
  final Map<String, VocabWord> _schedules = {};
  String? _scopePrefix;
  int _loadGeneration = 0;
  Future<void>? _loading;
  Future<void> _reviewQueue = Future.value();
  Future<void> _writeQueue = Future.value();

  static final List<VocabWord> _starterWords = [
    VocabWord(
      id: '1',
      word: 'Burnout',
      partOfSpeech: 'noun',
      ipa: '/ˈbɜːn.aʊt/',
      meaning: 'Kiệt sức',
      exampleSentence: 'Too much coding without coffee leads to burnout.',
      exampleTranslation:
          'Làm việc quá sức mà thiếu cà phê sẽ dẫn đến kiệt sức.',
      difficultyLevel: 'Good',
    ),
    VocabWord(
      id: '2',
      word: 'Boarding pass',
      partOfSpeech: 'noun phrase',
      ipa: '/ˈbɔː.dɪŋ ˌpɑːs/',
      meaning: 'Thẻ lên máy bay',
      exampleSentence: 'Please present your boarding pass at the counter.',
      exampleTranslation: 'Vui lòng xuất trình thẻ lên máy bay tại quầy.',
      difficultyLevel: 'Easy',
    ),
    VocabWord(
      id: '3',
      word: 'Window seat',
      partOfSpeech: 'noun phrase',
      ipa: '/ˈwɪn.dəʊ ˌsiːt/',
      meaning: 'Ghế cạnh cửa sổ',
      exampleSentence: 'I prefer a window seat to enjoy the sky view.',
      exampleTranslation: 'Tôi thích ghế cạnh cửa sổ để ngắm nhìn bầu trời.',
      difficultyLevel: 'Good',
    ),
    VocabWord(
      id: '4',
      word: 'Book a table',
      partOfSpeech: 'verb phrase',
      ipa: '/bʊk ə ˈteɪ.bəl/',
      meaning: 'Đặt bàn trước',
      exampleSentence: "I'd like to book a table for two tonight.",
      exampleTranslation: 'Tôi muốn đặt một bàn cho hai người tối nay.',
      difficultyLevel: 'Good',
    ),
    VocabWord(
      id: '5',
      word: 'Croissant',
      partOfSpeech: 'noun',
      ipa: '/krwɑːˈsɒ̃/',
      meaning: 'Bánh sừng bò',
      exampleSentence: 'I would like a fresh croissant and hot latte.',
      exampleTranslation: 'Tôi muốn một chiếc bánh sừng bò tươi và latte nóng.',
      difficultyLevel: 'Hard',
    ),
  ];

  /// Curated offline expansion bank used whenever Gemini AI is unreachable
  static final List<VocabWord> _curatedExpansionPool = [
    VocabWord(
      id: 'exp_1',
      word: 'Itinerary',
      partOfSpeech: 'noun',
      ipa: '/aɪˈtɪn.ə.rer.i/',
      meaning: 'Lịch trình',
      exampleSentence: 'Let me double-check our itinerary before the flight.',
      exampleTranslation: 'Để tôi kiểm tra lại lịch trình trước chuyến bay.',
    ),
    VocabWord(
      id: 'exp_2',
      word: 'Accommodation',
      partOfSpeech: 'noun',
      ipa: '/əˌkɒm.əˈdeɪ.ʃən/',
      meaning: 'Chỗ ở',
      exampleSentence: 'We booked a cozy accommodation near the station.',
      exampleTranslation: 'Chúng tôi đã đặt chỗ ở ấm cúng gần nhà ga.',
    ),
    VocabWord(
      id: 'exp_3',
      word: 'Negotiate',
      partOfSpeech: 'verb',
      ipa: '/nɪˈɡəʊ.ʃi.eɪt/',
      meaning: 'Đàm phán',
      exampleSentence: 'We need to negotiate a fair contract tomorrow.',
      exampleTranslation:
          'Chúng ta cần đàm phán hợp đồng công bằng vào ngày mai.',
    ),
    VocabWord(
      id: 'exp_4',
      word: 'Appetizer',
      partOfSpeech: 'noun',
      ipa: '/ˈæp.ə.taɪ.zər/',
      meaning: 'Món khai vị',
      exampleSentence: 'Would you like to order an appetizer first?',
      exampleTranslation: 'Bạn có muốn gọi món khai vị trước không?',
    ),
    VocabWord(
      id: 'exp_5',
      word: 'Souvenir',
      partOfSpeech: 'noun',
      ipa: '/ˌsuː.vəˈnɪər/',
      meaning: 'Quà lưu niệm',
      exampleSentence: 'I bought a cute souvenir for my sister.',
      exampleTranslation: 'Tôi mua một món quà lưu niệm dễ thương cho em gái.',
    ),
    VocabWord(
      id: 'exp_6',
      word: 'Reschedule',
      partOfSpeech: 'verb',
      ipa: '/ˌriːˈʃed.juːl/',
      meaning: 'Đổi lịch',
      exampleSentence: 'Can we reschedule our meeting to Friday?',
      exampleTranslation: 'Chúng ta đổi lịch họp sang thứ Sáu được không?',
    ),
    VocabWord(
      id: 'exp_7',
      word: 'Currency',
      partOfSpeech: 'noun',
      ipa: '/ˈkʌr.ən.si/',
      meaning: 'Tiền tệ',
      exampleSentence: 'Where can I exchange foreign currency here?',
      exampleTranslation: 'Tôi có thể đổi ngoại tệ ở đâu tại đây?',
    ),
    VocabWord(
      id: 'exp_8',
      word: 'Prescription',
      partOfSpeech: 'noun',
      ipa: '/prɪˈskrɪp.ʃən/',
      meaning: 'Đơn thuốc',
      exampleSentence: 'You need a doctor prescription for this medicine.',
      exampleTranslation: 'Bạn cần đơn thuốc của bác sĩ cho loại thuốc này.',
    ),
    VocabWord(
      id: 'exp_9',
      word: 'Receipt',
      partOfSpeech: 'noun',
      ipa: '/rɪˈsiːt/',
      meaning: 'Hóa đơn',
      exampleSentence: 'Please keep your receipt for warranty service.',
      exampleTranslation: 'Vui lòng giữ lại hóa đơn để bảo hành.',
    ),
    VocabWord(
      id: 'exp_10',
      word: 'Recommend',
      partOfSpeech: 'verb',
      ipa: '/ˌrek.əˈmend/',
      meaning: 'Gợi ý',
      exampleSentence: 'What dish would you recommend on this menu?',
      exampleTranslation: 'Bạn gợi ý món nào trong thực đơn này?',
    ),
    VocabWord(
      id: 'exp_11',
      word: 'Punctual',
      partOfSpeech: 'adjective',
      ipa: '/ˈpʌŋk.tʃu.əl/',
      meaning: 'Đúng giờ',
      exampleSentence: 'Being punctual shows respect to your teammates.',
      exampleTranslation: 'Đúng giờ thể hiện sự tôn trọng đồng đội.',
    ),
    VocabWord(
      id: 'exp_12',
      word: 'Collaborate',
      partOfSpeech: 'verb',
      ipa: '/kəˈlæb.ə.reɪt/',
      meaning: 'Hợp tác',
      exampleSentence: 'Our design and engineering teams collaborate daily.',
      exampleTranslation: 'Nhóm thiết kế và kỹ thuật hợp tác mỗi ngày.',
    ),
    VocabWord(
      id: 'exp_13',
      word: 'Departure',
      partOfSpeech: 'noun',
      ipa: '/dɪˈpɑː.tʃər/',
      meaning: 'Khởi hành',
      exampleSentence: 'Our departure gate has been changed to B4.',
      exampleTranslation: 'Cổng khởi hành của chúng ta đã đổi sang B4.',
    ),
    VocabWord(
      id: 'exp_14',
      word: 'Beverage',
      partOfSpeech: 'noun',
      ipa: '/ˈbev.ər.ɪdʒ/',
      meaning: 'Đồ uống',
      exampleSentence: 'Hot tea is my favorite winter beverage.',
      exampleTranslation: 'Trà nóng là đồ uống mùa đông yêu thích của tôi.',
    ),
    VocabWord(
      id: 'exp_15',
      word: 'Discount',
      partOfSpeech: 'noun',
      ipa: '/ˈdɪs.kaʊnt/',
      meaning: 'Giảm giá',
      exampleSentence: 'Students get a twenty percent discount today.',
      exampleTranslation: 'Sinh viên được giảm giá hai mươi phần trăm hôm nay.',
    ),
    VocabWord(
      id: 'exp_16',
      word: 'Priority',
      partOfSpeech: 'noun',
      ipa: '/praɪˈɒr.ə.ti/',
      meaning: 'Sự ưu tiên',
      exampleSentence: 'Finishing the client report is our top priority.',
      exampleTranslation: 'Hoàn thành báo cáo khách hàng là ưu tiên hàng đầu.',
    ),
    VocabWord(
      id: 'exp_17',
      word: 'Feedback',
      partOfSpeech: 'noun',
      ipa: '/ˈfiːd.bæk/',
      meaning: 'Phản hồi',
      exampleSentence: 'Thank you for your helpful feedback today.',
      exampleTranslation: 'Cảm ơn những phản hồi hữu ích của bạn hôm nay.',
    ),
    VocabWord(
      id: 'exp_18',
      word: 'Shortcut',
      partOfSpeech: 'noun',
      ipa: '/ˈʃɔːt.kʌt/',
      meaning: 'Đường tắt',
      exampleSentence: 'There is a quiet shortcut through the park.',
      exampleTranslation: 'Có một đường tắt yên tĩnh đi qua công viên.',
    ),
    VocabWord(
      id: 'exp_19',
      word: 'Emergency',
      partOfSpeech: 'noun',
      ipa: '/ɪˈmɜː.dʒən.si/',
      meaning: 'Khẩn cấp',
      exampleSentence: 'Call this hotline in case of an emergency.',
      exampleTranslation:
          'Hãy gọi đường dây nóng này trong trường hợp khẩn cấp.',
    ),
    VocabWord(
      id: 'exp_20',
      word: 'Translate',
      partOfSpeech: 'verb',
      ipa: '/trænsˈleɪt/',
      meaning: 'Dịch thuật',
      exampleSentence: 'Can you help me translate this short note?',
      exampleTranslation: 'Bạn giúp tôi dịch ghi chú ngắn này được không?',
    ),
  ];

  final List<VocabWord> _customWords = [];
  CurriculumModel? _lastCurriculum;

  @override
  VocabularyState build() {
    final generation = _loadGeneration + 1;
    _loading = _loadPersistedExtrasAndPacks().then((_) {
      if (!ref.mounted || generation != _loadGeneration) return;
      final existingCurriculum = ref.read(curriculumProvider);
      if (existingCurriculum != null) {
        syncFromCurriculum(existingCurriculum);
      }
    });
    return VocabularyState(
      words: List<VocabWord>.from(_starterWords),
      isLoading: true,
    );
  }

  Future<void> reloadForCurrentUser() {
    state = state.copyWith(isLoading: true, clearStorageError: true);
    _loading = _loadPersistedExtrasAndPacks();
    return _loading!;
  }

  String _wordKey(VocabWord word) => word.word.trim().toLowerCase();

  VocabWord _withProgress(VocabWord word, VocabWord? saved) => saved == null
      ? word
      : word.copyWith(
          difficultyLevel: saved.difficultyLevel,
          intervalDays: saved.intervalDays,
          nextReviewDate: saved.nextReviewDate,
          reviewCount: saved.reviewCount,
          lapseCount: saved.lapseCount,
          easeFactor: saved.easeFactor,
          lastReviewedAt: saved.lastReviewedAt,
        );

  Future<void> _loadPersistedExtrasAndPacks() async {
    final generation = ++_loadGeneration;
    try {
      final prefix = await AuthService.getUserStoragePrefix();
      if (!ref.mounted || generation != _loadGeneration) return;
      if (_scopePrefix != null && _scopePrefix != prefix) {
        _customWords.clear();
        _schedules.clear();
        _lastCurriculum = null;
        state = VocabularyState(
          words: List<VocabWord>.from(_starterWords),
          isLoading: true,
        );
      }
      _scopePrefix = prefix;
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || generation != _loadGeneration) return;
      if (prefix != await AuthService.getUserStoragePrefix() || generation != _loadGeneration) return;
      final completedKey = '$prefix$_keyCompletedPacks';
      final extraKey = '$prefix$_keyExtraWords';

      final savedPacks = prefs.getStringList(completedKey) ?? [];
      final completedSet = savedPacks
          .map((e) => int.tryParse(e))
          .whereType<int>()
          .toSet();

      final savedExtraRaw = prefs.getString(extraKey);
      if (savedExtraRaw != null && savedExtraRaw.isNotEmpty) {
        final decoded = jsonDecode(savedExtraRaw) as List<dynamic>;
        final localKeys = _customWords.map(_wordKey).toSet();
        for (final item in decoded) {
          if (item is Map) {
            final word = VocabWord.fromJson(Map<String, dynamic>.from(item));
            if (localKeys.add(_wordKey(word))) _customWords.add(word);
          }
        }
      }

      _schedules.clear();
      final scheduleRaw = prefs.getString('$prefix$_keySchedule');
      if (scheduleRaw != null && scheduleRaw.isNotEmpty) {
        final decoded = jsonDecode(scheduleRaw) as List<dynamic>;
        for (final item in decoded.whereType<Map>()) {
          final word = VocabWord.fromJson(Map<String, dynamic>.from(item));
          _schedules[_wordKey(word)] = word;
        }
      }

      if (_lastCurriculum != null) {
        syncFromCurriculum(_lastCurriculum!);
      } else if (_customWords.isNotEmpty) {
        final seen = <String>{};
        final merged = <VocabWord>[];
        for (final w in [...state.words, ..._customWords]) {
          final k = w.word.trim().toLowerCase();
          if (k.isNotEmpty && seen.add(k)) merged.add(w);
        }
        state = state.copyWith(words: merged);
      }

      final nextUncompleted = _firstUncompletedPack(
        completedSet,
        state.packCount,
      );
      state = state.copyWith(
        words: state.words
            .map((word) => _withProgress(word, _schedules[_wordKey(word)]))
            .toList(),
        completedPackIndices: completedSet,
        activePackIndex: nextUncompleted,
        isLoading: false,
        clearStorageError: true,
      );
    } catch (_) {
      if (ref.mounted && generation == _loadGeneration) {
        state = state.copyWith(
          isLoading: false,
          storageError: 'Không tải được lịch ôn đã lưu. Hãy thử lại.',
        );
      }
    }
  }

  int _firstUncompletedPack(Set<int> completed, int count) {
    if (count <= 0) return 0;
    for (int i = 0; i < count; i++) {
      if (!completed.contains(i)) return i;
    }
    return count - 1;
  }

  /// Sync ALL vocabulary words across EVERY unit & lesson of the generated roadmap
  void syncFromCurriculum(CurriculumModel curriculum) {
    _lastCurriculum = curriculum;
    final existingByKey = <String, VocabWord>{
      for (final w in state.words) w.word.trim().toLowerCase(): w,
    };

    final seen = <String>{};
    final synced = <VocabWord>[];

    // Collect every unique word across ALL generated units & lessons first
    for (final unit in curriculum.units) {
      for (final node in unit.nodes) {
        for (final word in node.vocabList) {
          final key = word.word.trim().toLowerCase();
          if (key.isEmpty || !seen.add(key)) continue;
          final prev = _schedules[key] ?? existingByKey[key];
          final normalizedWord = word.copyWith(
            meaning: DictionaryService.conciseMeaning(word.meaning),
          );
          synced.add(_withProgress(normalizedWord, prev));
        }
      }
    }

    // Append custom/AI-expanded words at the tail so newly unlocked Phần sit cleanly at the end!
    for (final custom in _customWords) {
      final key = custom.word.trim().toLowerCase();
      if (key.isNotEmpty && seen.add(key)) {
        synced.add(
          _withProgress(custom, _schedules[key] ?? existingByKey[key]),
        );
      }
    }

    if (synced.isEmpty) return;

    final safeIdx = state.currentIndex.clamp(0, synced.length - 1);
    final newCount = (synced.length / VocabularyState.packSize).ceil();
    final safePack = state.activePackIndex.clamp(0, newCount - 1);
    state = state.copyWith(
      words: synced,
      currentIndex: safeIdx,
      activePackIndex: safePack,
      isReviewCompleted: false,
    );
  }

  Future<void> resetToDefaults() async {
    _loadGeneration++;
    _customWords.clear();
    _schedules.clear();
    _lastCurriculum = null;
    state = VocabularyState(
      words: List<VocabWord>.from(_starterWords),
      isLoading: true,
    );
    _loading = _loadPersistedExtrasAndPacks();
    await _loading;
  }

  void selectPack(int packIndex) {
    if (packIndex < 0 || packIndex >= state.packCount) return;
    state = state.copyWith(activePackIndex: packIndex);
  }

  Future<void> markPackCompleted(int packIndex) async {
    final requestedGeneration = _loadGeneration;
    await _loading;
    if (requestedGeneration != _loadGeneration) return;
    final generation = _loadGeneration;
    final prefix = _scopePrefix;
    if (!ref.mounted ||
        prefix != await AuthService.getUserStoragePrefix() ||
        packIndex < 0 ||
        packIndex >= state.packCount ||
        state.completedPackIndices.contains(packIndex)) {
      return;
    }
    final nextCompleted = {...state.completedPackIndices, packIndex};
    state = state.copyWith(
      completedPackIndices: nextCompleted,
      activePackIndex: (packIndex + 1 < state.packCount)
          ? packIndex + 1
          : packIndex,
    );

    ref.read(userStatsProvider.notifier).addXp(20);
    ref.read(userStatsProvider.notifier).addGems(15);
    ref.read(userStatsProvider.notifier).incrementStreak();

    await _writeForScope(
      prefix!,
      generation,
      (prefs) => prefs.setStringList(
        '$prefix$_keyCompletedPacks',
        nextCompleted.map((e) => e.toString()).toList(),
      ),
    );
  }

  /// Fetch fresh unseen words (AI Gemini first, offline curated pool fallback)
  /// and append them as a brand-new Phần at the end of the vocabulary list!
  Future<int> generateAndAppendNewPack({
    String topicHint = 'daily conversation, travel & work',
  }) async {
    final requestedGeneration = _loadGeneration;
    await _loading;
    if (requestedGeneration != _loadGeneration) return 0;
    final generation = _loadGeneration;
    final prefix = _scopePrefix;
    if (!ref.mounted || prefix != await AuthService.getUserStoragePrefix()) {
      return 0;
    }
    if (state.isGeneratingNewPack) return 0;
    state = state.copyWith(isGeneratingNewPack: true);

    try {
      final existingWords = state.words.map((w) => w.word).toList();
      final existingLower = existingWords
          .map((e) => e.trim().toLowerCase())
          .toSet();

      List<VocabWord> fresh = await GeminiService.generateNewVocabBatch(
        excludeWords: existingWords,
        count: VocabularyState.packSize,
        topicHint: topicHint,
      );
      if (!ref.mounted ||
          generation != _loadGeneration ||
          prefix != await AuthService.getUserStoragePrefix()) {
        return 0;
      }

      // If AI is offline or returned fewer than 5 words, fill cleanly from curated non-duplicate pool
      if (fresh.length < VocabularyState.packSize) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        int i = 0;
        for (final cand in _curatedExpansionPool) {
          if (fresh.length >= VocabularyState.packSize) break;
          final k = cand.word.trim().toLowerCase();
          if (!existingLower.contains(k) &&
              !fresh.any((f) => f.word.trim().toLowerCase() == k)) {
            fresh.add(cand.copyWith(id: 'pool_${ts}_$i'));
            i++;
          }
        }
      }

      if (fresh.isNotEmpty) {
        for (final w in fresh) {
          final k = w.word.trim().toLowerCase();
          if (!existingLower.contains(k)) {
            _customWords.add(w);
            existingLower.add(k);
          }
        }
        final updatedWords = [...state.words, ...fresh];
        final newPackIdx =
            (updatedWords.length / VocabularyState.packSize).ceil() - 1;
        state = state.copyWith(
          words: updatedWords,
          activePackIndex: newPackIdx.clamp(0, 9999),
          isGeneratingNewPack: false,
        );
        await _persistCustomWords();
        return fresh.length;
      }
    } catch (_) {}

    if (ref.mounted && generation == _loadGeneration) {
      state = state.copyWith(isGeneratingNewPack: false);
    }
    return 0;
  }

  Future<void> _persistCustomWords() async {
    final prefix = _scopePrefix;
    if (prefix == null) return;
    final json = jsonEncode(_customWords.map((w) => w.toJson()).toList());
    await _writeForScope(
      prefix,
      _loadGeneration,
      (prefs) => prefs.setString('$prefix$_keyExtraWords', json),
    );
  }

  Future<bool> _writeForScope(
    String prefix,
    int generation,
    Future<bool> Function(SharedPreferences prefs) write,
  ) {
    final operation = _writeQueue.then((_) async {
      if (!ref.mounted ||
          generation != _loadGeneration ||
          prefix != await AuthService.getUserStoragePrefix()) {
        return false;
      }
      try {
        final prefs = await SharedPreferences.getInstance();
        if (generation != _loadGeneration) return false;
        if (!await write(prefs)) throw StateError('Storage refused write');
        return true;
      } catch (_) {
        if (ref.mounted && generation == _loadGeneration) {
          state = state.copyWith(
            storageError:
                'Chưa lưu được lịch ôn. Hãy thử lại trước khi đóng app.',
          );
        }
        return false;
      }
    });
    _writeQueue = operation.then<void>((_) {});
    return operation;
  }

  /// Saves one recall result before exposing its new due date. Pack study can
  /// record an actual answer even when it is not due; the review UI filters due.
  Future<bool> reviewWord(String id, String rating, {DateTime? now}) {
    final normalized = SpacedRepetitionService.normalizeRating(rating);
    final generationAtRequest = _loadGeneration;
    final operation = _reviewQueue.then((_) async {
      await _loading;
      final generation = _loadGeneration;
      final prefix = _scopePrefix;
      if (!ref.mounted ||
          generation != generationAtRequest ||
          prefix == null ||
          prefix != await AuthService.getUserStoragePrefix()) {
        return false;
      }
      final found = state.words.where((word) => word.id == id);
      if (found.isEmpty) return false;
      final current = found.first;
      final updated = SpacedRepetitionService.review(
        current,
        normalized,
        now: now,
      );
      final snapshot = {..._schedules, _wordKey(updated): updated};
      final encoded = jsonEncode(
        snapshot.values.map((word) => word.toJson()).toList(),
      );
      final saved = await _writeForScope(
        prefix,
        generation,
        (prefs) => prefs.setString('$prefix$_keySchedule', encoded),
      );
      if (!saved ||
          !ref.mounted ||
          generation != _loadGeneration ||
          prefix != await AuthService.getUserStoragePrefix()) {
        return false;
      }
      _schedules[_wordKey(updated)] = updated;
      state = state.copyWith(
        words: state.words
            .map(
              (word) => _wordKey(word) == _wordKey(updated)
                  ? _withProgress(word, updated)
                  : word,
            )
            .toList(),
        clearStorageError: true,
      );
      try {
        await ref
            .read(learningProgressProvider.notifier)
            .recordActivity(
              kind: 'review',
              sourceId: id,
              score: normalized == 'Again'
                  ? 0
                  : normalized == 'Hard'
                  ? 50
                  : 100,
            );
      } catch (_) {
        if (ref.mounted && generation == _loadGeneration) {
          state = state.copyWith(
            storageError: 'Đã lưu lịch ôn; tiến độ buổi học chưa lưu được.',
          );
        }
      }
      return true;
    });
    _reviewQueue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return operation;
  }

  void advanceToNextCard({bool passedSpeech = false}) {
    ref.read(userStatsProvider.notifier).addXp(passedSpeech ? 10 : 5);
    if (state.currentIndex + 1 < state.words.length) {
      state = state.copyWith(currentIndex: state.currentIndex + 1);
    } else {
      state = state.copyWith(isReviewCompleted: true);
      ref.read(userStatsProvider.notifier).addGems(15);
      ref.read(userStatsProvider.notifier).incrementStreak();
    }
  }

  void rateWord(String id, String rating) {
    unawaited(
      reviewWord(id, rating).then((saved) {
        if (saved && ref.mounted) advanceToNextCard();
      }),
    );
  }

  void addWord(VocabWord newWord) {
    unawaited(_addWord(newWord));
  }

  Future<void> _addWord(VocabWord newWord) async {
    final generation = _loadGeneration;
    await _loading;
    if (!ref.mounted ||
        generation != _loadGeneration ||
        _scopePrefix != await AuthService.getUserStoragePrefix()) {
      return;
    }
    final key = newWord.word.trim().toLowerCase();
    if (key.isEmpty) return;
    if (!_customWords.any((w) => w.word.trim().toLowerCase() == key)) {
      _customWords.add(newWord);
      _persistCustomWords();
    }
    if (state.words.any((w) => w.word.trim().toLowerCase() == key)) {
      return;
    }
    final updatedList = [...state.words, newWord];
    state = state.copyWith(words: updatedList);
    ref.read(userStatsProvider.notifier).addGems(5);
  }

  void resetSession() {
    state = state.copyWith(currentIndex: 0, isReviewCompleted: false);
  }

  List<String> getMissionWords() {
    if (state.words.isEmpty) return ['Boarding pass', 'Window seat'];
    return state.words.take(2).map((w) => w.word).toList();
  }
}

final vocabularyProvider =
    NotifierProvider<VocabularyNotifier, VocabularyState>(() {
      return VocabularyNotifier();
    });
