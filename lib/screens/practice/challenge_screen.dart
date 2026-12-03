import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../models/communication_challenge.dart';
import '../../models/chat_message.dart';
import '../../providers/challenge_history_provider.dart';
import '../../providers/learning_progress_provider.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../services/challenge_service.dart';
import '../../services/speech_service.dart';

typedef ChallengeReplySender =
    Future<Map<String, dynamic>> Function({
      required CommunicationChallenge challenge,
      required String message,
      required List<Map<String, String>> history,
    });
typedef ChallengeEvaluator =
    Future<ChallengeEvaluation> Function({
      required CommunicationChallenge challenge,
      required List<Map<String, String>> history,
    });

final challengeReplySenderProvider = Provider<ChallengeReplySender>(
  (ref) => ChallengeService.reply,
);
final challengeEvaluatorProvider = Provider<ChallengeEvaluator>(
  (ref) => ChallengeService.evaluate,
);

class ChallengeScreen extends ConsumerStatefulWidget {
  const ChallengeScreen({super.key});
  @override
  ConsumerState<ChallengeScreen> createState() => _ChallengeScreenState();
}

class _ChallengeScreenState extends ConsumerState<ChallengeScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  CommunicationChallenge? _challenge;
  final List<Map<String, String>> _history = [];
  final Map<int, GrammarFeedback> _corrections = {};
  String? _scope;
  String? _attemptId;
  String? _error;
  String? _failedMessage;
  bool _busy = false;
  bool _recording = false;
  bool _evaluating = false;
  bool _saved = false;
  bool _ready = false;
  int _session = 0;
  ChallengeEvaluation? _evaluation;

  @override
  void initState() {
    super.initState();
    Future.microtask(_initialize);
  }

  Future<void> _initialize() async {
    final scope = await AuthService.getUserStoragePrefix();
    if (!mounted) return;
    await ref.read(challengeHistoryProvider.notifier).reloadForCurrentUser();
    if (!mounted) return;
    await ref.read(learningProgressProvider.notifier).ensureLoaded();
    if (mounted)
      setState(() {
        _scope = scope;
        _ready = true;
      });
  }

  @override
  void dispose() {
    _session++;
    SpeechService().cancelListening();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _active(int version) async {
    final currentScope = await AuthService.getUserStoragePrefix();
    return mounted && version == _session && _scope == currentScope;
  }

  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _start(CommunicationChallenge challenge) async {
    if (_busy || _recording) return;
    await SpeechService().cancelListening();
    final scope = await AuthService.getUserStoragePrefix();
    if (!mounted) return;
    setState(() {
      _scope = scope;
      _session++;
      _challenge = challenge;
      _history
        ..clear()
        ..add({'role': 'assistant', 'content': challenge.opening});
      _corrections.clear();
      _evaluation = null;
      _error = null;
      _failedMessage = null;
      _attemptId = DateTime.now().microsecondsSinceEpoch.toString();
      _saved = false;
      _input.clear();
    });
  }

  Future<void> _send({bool retry = false}) async {
    final challenge = _challenge;
    final message = retry ? _failedMessage : _input.text.trim();
    if (challenge == null ||
        message == null ||
        message.isEmpty ||
        _busy ||
        _recording ||
        _evaluation != null)
      return;
    final version = _session;
    if (!await _active(version)) return;
    if (_history.length >= 31 && !retry) {
      setState(
        () => _error =
            'Cuộc trò chuyện đã đủ dài. Hãy đánh giá lượt này trước khi bắt đầu lại.',
      );
      return;
    }
    setState(() {
      if (!retry) {
        _history.add({'role': 'user', 'content': message});
        _input.clear();
      }
      _busy = true;
      _error = null;
      _failedMessage = null;
    });
    _showLatest();
    try {
      final response = await ref.read(challengeReplySenderProvider)(
        challenge: challenge,
        message: message,
        history: _history
            .map((turn) => Map<String, String>.from(turn))
            .toList(),
      );
      if (!await _active(version)) return;
      if (response['is_demo'] == true ||
          response['ai_reply'] is! String ||
          (response['ai_reply'] as String).trim().isEmpty) {
        throw const RoleplayException(
          'AI chưa trả lời hợp lệ. Hãy thử gửi lại.',
        );
      }
      GrammarFeedback? feedback;
      final rawFeedback = response['grammar_feedback'];
      if (rawFeedback is Map && rawFeedback['has_error'] == true) {
        feedback = GrammarFeedback.fromJson(
          Map<String, dynamic>.from(rawFeedback),
        );
      }
      final learnerIndex = _history.length - 1;
      setState(() {
        if (feedback != null) _corrections[learnerIndex] = feedback;
        _history.add({
          'role': 'assistant',
          'content': (response['ai_reply'] as String).trim(),
        });
      });
      if (feedback != null &&
          feedback.correctedSentence.trim().isNotEmpty &&
          await _active(version)) {
        try {
          await ref
              .read(learningProgressProvider.notifier)
              .addMistake(
                source: 'Thử thách giao tiếp',
                original: message,
                corrected: feedback.correctedSentence,
                explanation: feedback.explanation,
              );
        } catch (_) {
          if (await _active(version))
            setState(
              () => _error =
                  'AI đã trả lời; sổ lỗi chưa lưu được. Bạn có thể xem câu sửa dưới đây.',
            );
        }
      }
    } catch (error) {
      if (!await _active(version)) return;
      setState(() {
        _failedMessage = message;
        _error = error is RoleplayException
            ? error.message
            : 'Chưa nhận được phản hồi. Câu vừa gửi vẫn được giữ lại.';
      });
    } finally {
      if (mounted && version == _session) setState(() => _busy = false);
      _showLatest();
    }
  }

  Future<void> _toggleMic() async {
    if (_busy || _evaluation != null) return;
    if (_recording) {
      await SpeechService().stopListening();
      if (mounted) setState(() => _recording = false);
      return;
    }
    final version = _session;
    setState(() {
      _recording = true;
      _error = null;
    });
    final started = await SpeechService().startListening(
      preferredLocalePrefix: 'en',
      onResult: (words, isFinal) {
        if (!mounted || version != _session) return;
        setState(() {
          _input.text = words;
          _input.selection = TextSelection.collapsed(offset: words.length);
          if (isFinal) _recording = false;
        });
      },
      onStatus: (status) {
        if (mounted &&
            version == _session &&
            (status == 'done' || status == 'notListening')) {
          setState(() => _recording = false);
        }
      },
      onError: (_) {
        if (mounted && version == _session)
          setState(() {
            _recording = false;
            _error =
                'Chưa nhận được giọng nói. Bạn có thể nhập câu trả lời hoặc bấm micro để thử lại.';
          });
      },
    );
    if (!started && mounted && version == _session)
      setState(() {
        _recording = false;
        _error =
            'Micro chưa sẵn sàng. Bạn vẫn có thể nhập chữ để làm thử thách.';
      });
  }

  Future<void> _evaluate() async {
    final challenge = _challenge;
    if (challenge == null || _busy || _recording || _failedMessage != null)
      return;
    final version = _session;
    if (!await _active(version)) return;
    setState(() {
      _busy = true;
      _evaluating = true;
      _error = null;
    });
    try {
      final evaluation =
          _evaluation ??
          await ref.read(challengeEvaluatorProvider)(
            challenge: challenge,
            history: _history
                .map((turn) => Map<String, String>.from(turn))
                .toList(),
          );
      if (!await _active(version)) return;
      setState(() => _evaluation = evaluation);
      await ref
          .read(challengeHistoryProvider.notifier)
          .save(
            ChallengeAttempt(
              id: _attemptId!,
              completedAt: DateTime.now(),
              evaluation: evaluation,
              history: List.of(_history),
            ),
            accountScope: _scope!,
          );
      if (!await _active(version)) return;
      await ref
          .read(learningProgressProvider.notifier)
          .recordActivity(
            kind: 'challenge',
            sourceId: challenge.id,
            score: evaluation.score,
          );
      if (await _active(version)) setState(() => _saved = true);
    } catch (error) {
      if (!await _active(version)) return;
      setState(
        () => _error = error is RoleplayException
            ? error.message
            : 'Chưa lưu được kết quả. Giữ nguyên cuộc trò chuyện và nhấn Lưu lại.',
      );
    } finally {
      if (mounted && version == _session)
        setState(() {
          _busy = false;
          _evaluating = false;
        });
      _showLatest();
    }
  }

  Widget _notice(String text, {bool error = false}) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: error ? AppColors.redLight : AppColors.greenBackground,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          height: 1.5,
          color: error ? AppColors.redShadow : AppColors.forest,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(challengeHistoryProvider);
    final challenge = _challenge;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thử thách giao tiếp'),
        actions: [
          if (challenge != null)
            IconButton(
              tooltip: 'Chọn tình huống khác',
              onPressed: _busy
                  ? null
                  : () async {
                      await SpeechService().cancelListening();
                      if (mounted)
                        setState(() {
                          _session++;
                          _recording = false;
                          _challenge = null;
                          _error = null;
                        });
                    },
              icon: const Icon(Icons.view_list_outlined),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: !_ready
                ? const Center(child: CircularProgressIndicator())
                : challenge == null
                ? _chooser(history)
                : _conversation(challenge),
          ),
        ),
      ),
    );
  }

  Widget _chooser(ChallengeHistoryState history) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
    children: [
      const Text(
        'Dùng tiếng Anh để giải quyết việc thật',
        style: TextStyle(
          fontSize: 27,
          height: 1.2,
          fontWeight: FontWeight.w800,
          letterSpacing: -.6,
          color: AppColors.forest,
        ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Chọn tình huống, trao đổi ít nhất hai lượt và nhận góp ý theo từng mục tiêu. Đây là hội thoại giả lập, cần kết nối AI.',
        style: TextStyle(
          fontSize: 15,
          height: 1.6,
          color: AppColors.textMedium,
        ),
      ),
      const SizedBox(height: 24),
      if (history.error != null) _notice(history.error!, error: true),
      for (final challenge in CommunicationChallenge.all) ...[
        Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _start(challenge),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    challenge.id == 'hotel'
                        ? Icons.hotel_outlined
                        : challenge.id == 'restaurant'
                        ? Icons.restaurant_outlined
                        : Icons.train_outlined,
                    color: AppColors.green,
                    size: 28,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    challenge.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    challenge.brief,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: AppColors.textMedium,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Bắt đầu thử thách',
                          style: TextStyle(
                            color: AppColors.green,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(Icons.arrow_forward_rounded, color: AppColors.green),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (history.isLoading) const LinearProgressIndicator(),
      const SizedBox(height: 16),
      const Text(
        'Những lần thực hành gần đây',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      if (history.attempts.isEmpty && !history.isLoading)
        const Text(
          'Kết quả sẽ được lưu sau khi AI đánh giá cuộc trò chuyện đầu tiên.',
          style: TextStyle(
            fontSize: 14,
            height: 1.6,
            color: AppColors.textMedium,
          ),
        ),
      for (final attempt in history.attempts.take(8))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            CommunicationChallenge.byId(attempt.evaluation.challengeId).title,
          ),
          subtitle: Text(
            '${attempt.completedAt.day}/${attempt.completedAt.month} · ${attempt.evaluation.criteria.where((c) => c.achieved).length}/${attempt.evaluation.criteria.length} mục tiêu',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _ChallengeResultPage(attempt: attempt),
            ),
          ),
        ),
    ],
  );

  Widget _conversation(CommunicationChallenge challenge) {
    final userTurns = _history.where((turn) => turn['role'] == 'user').length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            children: [
              Text(
                challenge.title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                challenge.brief,
                style: const TextStyle(fontSize: 15, height: 1.6),
              ),
              const SizedBox(height: 12),
              for (final criterion in challenge.criteria.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.radio_button_unchecked,
                        size: 18,
                        color: AppColors.textMedium,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          criterion,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: AppColors.textMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 32),
              for (int i = 0; i < _history.length; i++) ...[
                Align(
                  alignment: _history[i]['role'] == 'user'
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    constraints: const BoxConstraints(maxWidth: 570),
                    decoration: BoxDecoration(
                      color: _history[i]['role'] == 'user'
                          ? AppColors.greenBackground
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _history[i]['role'] == 'user'
                              ? 'Bạn'
                              : challenge.role,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textMedium,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          _history[i]['content']!,
                          style: const TextStyle(fontSize: 16, height: 1.55),
                        ),
                        if (_corrections[i] case final feedback?) ...[
                          const Divider(height: 24),
                          Text(
                            feedback.correctedSentence,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.5,
                              color: AppColors.green,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            feedback.explanation,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: AppColors.textMedium,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _evaluating
                        ? 'Đang đối chiếu từng mục tiêu…'
                        : 'Người đối thoại đang trả lời…',
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (_error != null) _notice(_error!, error: true),
              if (_failedMessage != null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _send(retry: true),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Gửi lại câu vừa rồi'),
                ),
              if (_evaluation case final evaluation?) ...[
                _ChallengeResult(evaluation: evaluation),
                const SizedBox(height: 20),
                if (!_saved)
                  FilledButton(
                    onPressed: _busy ? null : _evaluate,
                    child: const Text('Lưu lại kết quả'),
                  ),
                if (_saved)
                  _notice('Đã lưu kết quả và cập nhật buổi học hôm nay.'),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _start(challenge),
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text('Thử lại tình huống'),
                ),
              ] else ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed:
                      userTurns >= 2 &&
                          !_busy &&
                          !_recording &&
                          _failedMessage == null
                      ? _evaluate
                      : null,
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Kết thúc và đánh giá'),
                ),
                const SizedBox(height: 8),
                Text(
                  userTurns < 2
                      ? 'Cần ít nhất 2 lượt trả lời của bạn để đánh giá ($userTurns/2).'
                      : 'AI sẽ đọc cả cuộc trò chuyện để kiểm tra từng mục tiêu.',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppColors.textMedium,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_evaluation == null)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.cardBorder)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _input,
                  enabled: !_busy && _failedMessage == null,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    labelText: _recording
                        ? 'Đang nghe bạn nói…'
                        : 'Câu trả lời bằng tiếng Anh',
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: _recording
                          ? 'Dừng micro'
                          : 'Nhập bằng giọng nói',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: _busy || _failedMessage != null
                          ? null
                          : _toggleMic,
                      icon: Icon(
                        _recording
                            ? Icons.stop_rounded
                            : Icons.mic_none_rounded,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            _busy ||
                                _recording ||
                                _failedMessage != null ||
                                _input.text.trim().isEmpty
                            ? null
                            : _send,
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text('Gửi câu trả lời'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ChallengeResult extends StatelessWidget {
  final ChallengeEvaluation evaluation;
  const _ChallengeResult({required this.evaluation});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(height: 32),
      Text(
        evaluation.success
            ? 'Bạn đã đạt các mục tiêu'
            : 'Cùng thử lại phần còn thiếu',
        style: const TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w800,
          color: AppColors.forest,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        '${evaluation.criteria.where((c) => c.achieved).length}/${evaluation.criteria.length} mục tiêu · ${evaluation.score}/100',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.green,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        evaluation.summary,
        style: const TextStyle(fontSize: 15, height: 1.6),
      ),
      const SizedBox(height: 16),
      for (final criterion in evaluation.criteria)
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                criterion.achieved
                    ? Icons.check_circle_outline
                    : Icons.lightbulb_outline,
                color: criterion.achieved ? AppColors.green : AppColors.orange,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${criterion.achieved ? 'Đạt' : 'Cần luyện'} · ${CommunicationChallenge.byId(evaluation.challengeId).criteria[criterion.id]}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      criterion.feedback,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: AppColors.textMedium,
                      ),
                    ),
                    if (criterion.evidence.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Bạn đã nói: “${criterion.evidence}”',
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      const Text(
        'Câu có thể dùng lần tới',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 10),
      for (final suggestion in evaluation.nextTry)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SelectableText(
            suggestion,
            style: const TextStyle(
              fontSize: 15,
              height: 1.6,
              color: AppColors.green,
            ),
          ),
        ),
    ],
  );
}

class _ChallengeResultPage extends StatelessWidget {
  final ChallengeAttempt attempt;
  const _ChallengeResultPage({required this.attempt});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lần thực hành đã lưu')),
    body: SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                CommunicationChallenge.byId(
                  attempt.evaluation.challengeId,
                ).title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              _ChallengeResult(evaluation: attempt.evaluation),
              const Divider(height: 32),
              const Text(
                'Cuộc trò chuyện',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              for (final turn in attempt.history)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '${turn['role'] == 'user' ? 'Bạn' : 'AI'}: ${turn['content']}',
                    style: const TextStyle(fontSize: 15, height: 1.6),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
