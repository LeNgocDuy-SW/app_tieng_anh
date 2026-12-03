import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_card.dart';
import '../../core/widgets/tap_translate_text.dart';
import '../../models/vocab_word.dart';
import '../../providers/vocabulary_provider.dart';
import '../../services/api_client.dart';
import '../../services/audio_service.dart';
import '../../services/speech_service.dart';

class TranslatorScreen extends ConsumerStatefulWidget {
  const TranslatorScreen({super.key});
  @override
  ConsumerState<TranslatorScreen> createState() => _TranslatorScreenState();
}

class _TranslatorScreenState extends ConsumerState<TranslatorScreen> {
  static const _sampleInput = 'Tôi muốn đặt một bàn cho hai người tối nay';
  static const _maxCharacters = 1000;
  final _inputController = TextEditingController(text: _sampleInput);
  String _sourceLang = 'vi';
  String _targetLang = 'en';
  String _resultSourceLang = 'vi';
  String _resultTargetLang = 'en';
  String? _selectedChunk = 'to book';
  bool _isLoading = false;
  bool _isCardSaved = false;
  bool _isListening = false;
  bool _copied = false;
  bool _speechHadWords = false;
  int _speechSession = 0;
  String? _speechError;
  String? _translationError;
  TranslationResult? _result = TranslationResult(
    originalText: _sampleInput,
    translatedText: "I'd like to book a table for two tonight.",
    chunks: ["I'd like", 'to book', 'a table', 'for two', 'tonight'],
    phraseSpotlight: 'Book a table',
    phraseSpotlightMeaning: 'Đặt bàn',
    politenessTip:
        'Dùng “I’d like” khi đưa ra lời đề nghị lịch sự, chẳng hạn khi đặt bàn hoặc gọi món.',
    sentenceAnatomy: [
      {
        'chunk': "I'd like",
        'origin': 'Tôi muốn (lịch sự)',
        'role': 'Lời đề nghị',
      },
      {'chunk': 'to book', 'origin': 'đặt', 'role': 'Động từ nguyên mẫu'},
      {'chunk': 'a table', 'origin': 'một bàn', 'role': 'Tân ngữ'},
      {'chunk': 'for two', 'origin': 'cho hai người', 'role': 'Cụm giới từ'},
      {'chunk': 'tonight', 'origin': 'tối nay', 'role': 'Thời gian'},
    ],
    isDemo: true,
  );

  @override
  void initState() {
    super.initState();
    _inputController.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() => _translationError = null);
  }

  @override
  void dispose() {
    _speechSession++;
    SpeechService().cancelListening();
    AudioService().stop();
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    super.dispose();
  }

  String _languageName(String code) =>
      code == 'vi' ? 'Tiếng Việt' : 'Tiếng Anh';

  Future<void> _swapLanguages() async {
    if (_isLoading) return;
    _speechSession++;
    await SpeechService().cancelListening();
    await AudioService().stop();
    if (!mounted) return;
    final previousResult = _result;
    final inputMatchesResult =
        previousResult != null &&
        _inputController.text.trim() == previousResult.originalText.trim();
    setState(() {
      final source = _sourceLang;
      _sourceLang = _targetLang;
      _targetLang = source;
      _isListening = false;
      _speechError = null;
      _translationError = null;
      _result = null;
      _selectedChunk = null;
      _isCardSaved = false;
      _copied = false;
      if (inputMatchesResult) {
        _inputController.text = previousResult.translatedText;
      }
    });
    HapticFeedback.selectionClick();
  }

  void _finishVoiceInput(int session) {
    if (!mounted || session != _speechSession || !_isListening) return;
    setState(() => _isListening = false);
    if (_speechHadWords && _inputController.text.trim().isNotEmpty) {
      _handleTranslate();
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_isLoading) return;
    if (_isListening) {
      final session = _speechSession;
      await SpeechService().stopListening();
      _finishVoiceInput(session);
      return;
    }
    final session = ++_speechSession;
    setState(() {
      _isListening = true;
      _speechHadWords = false;
      _speechError = null;
    });
    await AudioService().stop();
    if (!mounted || session != _speechSession) return;
    try {
      final started = await SpeechService().startListening(
        preferredLocalePrefix: _sourceLang,
        onResult: (words, isFinal) {
          if (!mounted || session != _speechSession) return;
          if (words.trim().isNotEmpty) {
            _speechHadWords = true;
            _inputController.text = words.length > _maxCharacters
                ? words.substring(0, _maxCharacters)
                : words;
          }
          if (isFinal) _finishVoiceInput(session);
        },
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            _finishVoiceInput(session);
          }
        },
        onError: (_) {
          if (!mounted || session != _speechSession) return;
          setState(() {
            _isListening = false;
            _speechError =
                'Chưa nghe rõ. Hãy thử lại hoặc nhập nội dung bên dưới.';
          });
        },
      );
      if (!started && mounted && session == _speechSession) {
        setState(() {
          _isListening = false;
          _speechError =
              'Hãy cho phép dùng micro. Bạn vẫn có thể nhập nội dung để dịch.';
        });
      }
    } catch (_) {
      if (!mounted || session != _speechSession) return;
      setState(() {
        _isListening = false;
        _speechError = 'Không thể bật micro lúc này. Hãy thử nhập nội dung.';
      });
    }
  }

  Future<void> _handleTranslate() async {
    final query = _inputController.text.trim();
    if (query.isEmpty || _isLoading) return;
    final source = _sourceLang;
    final target = _targetLang;
    _speechSession++;
    setState(() {
      _isLoading = true;
      _isListening = false;
      _translationError = null;
      _speechError = null;
    });
    FocusScope.of(context).unfocus();
    try {
      await SpeechService().cancelListening();
      final result = await ApiClient.translateAndAnalyze(
        text: query,
        sourceLang: source,
        targetLang: target,
      );
      if (!mounted) return;
      if (result.translatedText.trim().isEmpty) {
        throw StateError('Chưa nhận được bản dịch. Hãy thử lại.');
      }
      setState(() {
        _result = result;
        _resultSourceLang = source;
        _resultTargetLang = target;
        _selectedChunk = result.chunks.isEmpty ? null : result.chunks.first;
        _isCardSaved = false;
        _copied = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _translationError =
            'Chưa thể dịch nội dung này. Kiểm tra kết nối hoặc thử lại sau. Nội dung bạn nhập vẫn được giữ lại.';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _copyTranslation() async {
    final result = _result;
    if (result == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: result.translatedText));
      if (mounted) setState(() => _copied = true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa thể sao chép. Hãy thử lại.')),
      );
    }
  }

  void _saveToFlashcards() {
    final result = _result;
    if (result == null || _isCardSaved || _isLoading) return;
    final englishIsOutput = _resultTargetLang == 'en';
    final englishText = englishIsOutput
        ? result.translatedText
        : result.originalText;
    final vietnameseText = englishIsOutput
        ? result.originalText
        : result.translatedText;
    final hasPhraseMeaning =
        englishIsOutput &&
        result.phraseSpotlight.trim().isNotEmpty &&
        result.phraseSpotlightMeaning.trim().isNotEmpty;
    final phrase = hasPhraseMeaning
        ? result.phraseSpotlight.trim()
        : englishText.trim();
    final meaning = hasPhraseMeaning
        ? result.phraseSpotlightMeaning.split('\n').first.trim()
        : vietnameseText.trim();
    ref
        .read(vocabularyProvider.notifier)
        .addWord(
          VocabWord(
            id: 'translation_${DateTime.now().microsecondsSinceEpoch}',
            word: phrase,
            partOfSpeech: 'phrase',
            ipa: '',
            meaning: meaning,
            exampleSentence: englishText,
            exampleTranslation: vietnameseText,
          ),
        );
    setState(() => _isCardSaved = true);
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã lưu vào kho từ vựng để ôn lại.')),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeading(
                  eyebrow: 'HIỂU Ý, NÓI TỰ NHIÊN',
                  title: 'Góc dịch thuật',
                  subtitle: 'Từ điều bạn nghĩ, đến điều bạn muốn nói.',
                  icon: Icons.translate_rounded,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _inputCard()),
                            const SizedBox(width: 16),
                            Expanded(child: _resultCard()),
                          ],
                        )
                      else ...[
                        _inputCard(),
                        const SizedBox(height: 16),
                        _resultCard(),
                      ],
                      if (_result != null) ...[
                        const SizedBox(height: 16),
                        _breakdownCard(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _inputCard() => DuoCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _languageLabel(_sourceLang, 'TỪ')),
            IconButton.filledTonal(
              key: const Key('translator-swap'),
              tooltip: 'Đổi chiều dịch',
              onPressed: _isLoading ? null : _swapLanguages,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: AppColors.greenLight,
                foregroundColor: AppColors.greenShadow,
              ),
              icon: const Icon(Icons.swap_horiz_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(child: _languageLabel(_targetLang, 'SANG')),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('translator-input'),
          controller: _inputController,
          enabled: !_isLoading,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxCharacters)],
          style: const TextStyle(
            fontSize: 18,
            height: 1.55,
            color: AppColors.textDark,
          ),
          decoration: InputDecoration(
            labelText: 'Nội dung ${_languageName(_sourceLang).toLowerCase()}',
            alignLabelWithHint: true,
            hintText: 'Bạn muốn nói điều gì?',
            contentPadding: const EdgeInsets.all(16),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '${_inputController.text.characters.length}/$_maxCharacters ký tự',
                key: const Key('translator-character-count'),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMedium,
                ),
              ),
            ),
            IconButton(
              key: const Key('translator-clear'),
              tooltip: 'Xóa nội dung',
              onPressed: _isLoading || _inputController.text.isEmpty
                  ? null
                  : _inputController.clear,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.close_rounded, size: 22),
            ),
            IconButton.filledTonal(
              tooltip: _isListening
                  ? 'Dừng nghe và dịch'
                  : 'Nhập bằng giọng nói',
              onPressed: _isLoading ? null : _toggleVoiceInput,
              isSelected: _isListening,
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: _isListening
                    ? AppColors.green
                    : AppColors.greenBackground,
                foregroundColor: _isListening
                    ? Colors.white
                    : AppColors.greenShadow,
              ),
              icon: Icon(
                _isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
              ),
            ),
          ],
        ),
        if (_isListening)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Đang nghe… Nói rõ từng câu, Capy sẽ giúp bạn dịch.',
              style: TextStyle(color: AppColors.greenShadow, height: 1.5),
            ),
          ),
        if (_speechError != null) _inlineError(_speechError!),
        if (_translationError != null) _inlineError(_translationError!),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: DuoButton(
            key: const Key('translator-submit'),
            text: _isLoading ? 'Đang dịch…' : 'Dịch câu này',
            icon: Icons.translate_rounded,
            height: 52,
            isLoading: _isLoading,
            onPressed: _inputController.text.trim().isEmpty || _isLoading
                ? null
                : _handleTranslate,
          ),
        ),
      ],
    ),
  );

  Widget _languageLabel(String code, String eyebrow) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        eyebrow,
        style: const TextStyle(
          color: AppColors.textMedium,
          fontSize: 11,
          letterSpacing: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        _languageName(code),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ],
  );

  Widget _resultCard() {
    final result = _result;
    return DuoCard(
      padding: const EdgeInsets.all(20),
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        child: result == null
            ? const Padding(
                key: ValueKey('empty-translation'),
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 32,
                      color: AppColors.green,
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Câu nói của bạn, tự nhiên hơn.',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Nhập một câu và chọn “Dịch câu này” để bắt đầu.',
                      style: TextStyle(
                        height: 1.6,
                        color: AppColors.textMedium,
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                key: ValueKey('${_resultTargetLang}_${result.translatedText}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BẢN DỊCH · ${_languageName(_resultTargetLang).toUpperCase()}',
                    style: const TextStyle(
                      fontSize: 11,
                      letterSpacing: .8,
                      fontWeight: FontWeight.w700,
                      color: AppColors.greenShadow,
                    ),
                  ),
                  if (result.isDemo) ...[
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: AppColors.textMedium,
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Bản dịch mẫu để bạn khám phá',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  TapTranslateText(
                    result.translatedText,
                    toVietnamese: _resultTargetLang == 'en',
                    style: const TextStyle(
                      fontSize: 23,
                      height: 1.5,
                      letterSpacing: -.35,
                      fontWeight: FontWeight.w700,
                      color: AppColors.forest,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _action(
                        icon: Icons.volume_up_outlined,
                        label: 'Nghe',
                        onPressed: () => AudioService().speak(
                          result.translatedText,
                          language: _resultTargetLang,
                        ),
                      ),
                      _action(
                        icon: Icons.slow_motion_video_rounded,
                        label: 'Nghe chậm',
                        onPressed: () => AudioService().speak(
                          result.translatedText,
                          isSlow: true,
                          language: _resultTargetLang,
                        ),
                      ),
                      _action(
                        icon: _copied
                            ? Icons.check_rounded
                            : Icons.copy_outlined,
                        label: _copied ? 'Đã sao chép' : 'Sao chép',
                        onPressed: _copyTranslation,
                      ),
                    ],
                  ),
                  if (result.chunks.isNotEmpty) ...[
                    const Divider(height: 32),
                    const Text(
                      'Chạm vào cụm từ để hiểu cấu trúc',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMedium,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: result.chunks.map(_chunkButton).toList(),
                    ),
                    if (_selectedChunk != null) ...[
                      const SizedBox(height: 12),
                      _selectedChunkDetail(result),
                    ],
                  ],
                  if (_inputController.text.trim() !=
                          result.originalText.trim() ||
                      _sourceLang != _resultSourceLang)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text(
                        'Bạn đã sửa nội dung. Dịch lại để cập nhật kết quả.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AppColors.textMedium,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _chunkButton(String chunk) {
    final selected = chunk == _selectedChunk;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.greenLight : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _selectedChunk = chunk),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Text(
              chunk,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.greenShadow : AppColors.textDark,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _selectedChunkDetail(TranslationResult result) {
    final matches = result.sentenceAnatomy.where(
      (row) => row['chunk'] == _selectedChunk,
    );
    if (matches.isEmpty) return const SizedBox.shrink();
    final row = matches.first;
    return Semantics(
      liveRegion: true,
      child: Text(
        [row['origin'], row['role']]
            .whereType<String>()
            .where((text) => text.trim().isNotEmpty)
            .join(' · '),
        style: const TextStyle(
          fontSize: 13,
          height: 1.6,
          color: AppColors.greenShadow,
        ),
      ),
    );
  }

  Widget _breakdownCard() {
    final result = _result!;
    final englishIsOutput = _resultTargetLang == 'en';
    final hasPhraseMeaning =
        englishIsOutput &&
        result.phraseSpotlight.trim().isNotEmpty &&
        result.phraseSpotlightMeaning.trim().isNotEmpty;
    final savedText = hasPhraseMeaning
        ? result.phraseSpotlight
        : englishIsOutput
        ? result.translatedText
        : result.originalText;
    final meaning = hasPhraseMeaning
        ? result.phraseSpotlightMeaning
        : englishIsOutput
        ? result.originalText
        : result.translatedText;
    return DuoCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.bookmark_border_rounded,
                color: AppColors.green,
                size: 24,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Hiểu thêm một chút',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'CỤM TỪ ĐỂ GHI NHỚ',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: .8,
              fontWeight: FontWeight.w700,
              color: AppColors.textMedium,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            savedText,
            style: const TextStyle(
              fontSize: 21,
              height: 1.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (meaning.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              meaning,
              style: const TextStyle(
                fontSize: 14,
                height: 1.6,
                color: AppColors.textMedium,
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _isCardSaved || _isLoading ? null : _saveToFlashcards,
            icon: Icon(
              _isCardSaved
                  ? Icons.check_circle_outline_rounded
                  : Icons.add_rounded,
            ),
            label: Text(_isCardSaved ? 'Đã lưu vào kho từ' : 'Lưu để ôn lại'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: AppColors.greenShadow,
              side: const BorderSide(color: AppColors.cardBorder),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
          if (result.politenessTip.trim().isNotEmpty) ...[
            const Divider(height: 36),
            const Row(
              children: [
                Icon(
                  Icons.lightbulb_outline_rounded,
                  color: AppColors.orangeShadow,
                  size: 22,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Nói sao cho tự nhiên?',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              result.politenessTip,
              style: const TextStyle(
                fontSize: 14,
                height: 1.7,
                color: AppColors.textMedium,
              ),
            ),
          ],
          if (result.sentenceAnatomy.isNotEmpty) ...[
            const Divider(height: 36),
            const Text(
              'Từng phần trong câu',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ...result.sentenceAnatomy.map((row) {
              final selected = row['chunk'] == _selectedChunk;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 3,
                      height: 38,
                      margin: const EdgeInsets.only(right: 12, top: 2),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.green
                            : AppColors.cardBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row['chunk'] ?? '',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? AppColors.greenShadow
                                  : AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [row['origin'], row['role']]
                                .whereType<String>()
                                .where((text) => text.trim().isNotEmpty)
                                .join(' · '),
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.6,
                              color: AppColors.textMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label),
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      foregroundColor: AppColors.greenShadow,
      backgroundColor: AppColors.greenBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );

  Widget _inlineError(String message) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        message,
        style: const TextStyle(
          fontSize: 13,
          height: 1.6,
          color: AppColors.redShadow,
        ),
      ),
    ),
  );
}
