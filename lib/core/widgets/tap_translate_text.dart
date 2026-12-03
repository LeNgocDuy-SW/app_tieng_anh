import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';
import '../../services/audio_service.dart';
import '../../services/dictionary_service.dart';

/// Displays interactive text where tapping ANY word opens a compact popup
/// showing ONLY the direct concise translation (no verbose explanations).
class TapTranslateText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;
  final bool toVietnamese;
  final Map<String, String>? knownWordMeanings;

  const TapTranslateText(
    this.text, {
    super.key,
    this.style,
    this.textAlign = TextAlign.start,
    this.toVietnamese = true,
    this.knownWordMeanings,
  });

  @override
  State<TapTranslateText> createState() => _TapTranslateTextState();
}

class _TapTranslateTextState extends State<TapTranslateText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final baseStyle =
        widget.style ??
        TextStyle(
          fontFamily: 'CapySans',
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.textDark,
        );

    final matches = RegExp(r'\S+|\s+').allMatches(widget.text);
    final List<InlineSpan> spans = [];

    for (final m in matches) {
      final token = m.group(0)!;
      if (token.trim().isEmpty) {
        spans.add(TextSpan(text: token, style: baseStyle));
        continue;
      }

      final cleanWord = token.replaceAll(
        RegExp(r'''^[^a-zA-Z0-9\u00C0-\u1EF9]+|[^a-zA-Z0-9\u00C0-\u1EF9']+$'''),
        '',
      );
      if (cleanWord.isEmpty) {
        spans.add(TextSpan(text: token, style: baseStyle));
        continue;
      }

      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          final hint = widget.knownWordMeanings?[cleanWord.toLowerCase()];
          showTapWordTranslationPopup(
            context,
            cleanWord,
            toVietnamese: widget.toVietnamese,
            knownMeaning: hint,
          );
        };
      _recognizers.add(recognizer);

      spans.add(
        TextSpan(text: token, style: baseStyle, recognizer: recognizer),
      );
    }

    return Text.rich(TextSpan(children: spans), textAlign: widget.textAlign);
  }
}

/// Shows a sleek, compact translation dialog showing ONLY the word + concise direct meaning.
Future<void> showTapWordTranslationPopup(
  BuildContext context,
  String rawWord, {
  bool toVietnamese = true,
  String? knownMeaning,
}) async {
  final cleanWord = rawWord.trim();
  if (cleanWord.isEmpty) return;

  HapticFeedback.selectionClick();
  AudioService().playTapPop();

  await showDialog<void>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) => _QuickTranslateDialog(
      word: cleanWord,
      toVietnamese: toVietnamese,
      knownMeaning: knownMeaning != null
          ? DictionaryService.conciseMeaning(knownMeaning)
          : null,
    ),
  );
}

class _QuickTranslateDialog extends StatelessWidget {
  final String word;
  final bool toVietnamese;
  final String? knownMeaning;

  const _QuickTranslateDialog({
    required this.word,
    required this.toVietnamese,
    this.knownMeaning,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFBAE6FD), width: 2),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 270),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      word,
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textDark,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      AudioService().speakWord(word);
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.blueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.volume_up_rounded,
                        size: 18,
                        color: AppColors.blue,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => Navigator.of(ctxOrContext(context)).pop(),
                    borderRadius: BorderRadius.circular(12),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppColors.textLight,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (knownMeaning != null && knownMeaning!.isNotEmpty)
                Text(
                  knownMeaning!,
                  style: TextStyle(
                    fontFamily: 'CapySans',
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.greenShadow,
                  ),
                )
              else
                FutureBuilder<String?>(
                  future: DictionaryService.quickTranslateWord(
                    word,
                    toVietnamese: toVietnamese,
                  ),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Row(
                        children: [
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Đang dịch...',
                            style: TextStyle(
                              fontFamily: 'CapySans',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMedium,
                            ),
                          ),
                        ],
                      );
                    }
                    final meaning = snapshot.data;
                    return Text(
                      (meaning != null && meaning.isNotEmpty)
                          ? meaning
                          : 'Không tìm thấy nghĩa',
                      style: TextStyle(
                        fontFamily: 'CapySans',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: (meaning != null && meaning.isNotEmpty)
                            ? AppColors.greenShadow
                            : AppColors.textMedium,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  BuildContext ctxOrContext(BuildContext context) => context;
}
