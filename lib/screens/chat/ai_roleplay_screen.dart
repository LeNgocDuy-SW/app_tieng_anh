import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_chrome.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../core/widgets/duo_button.dart';
import '../../core/widgets/duo_progress_bar.dart';
import '../../core/widgets/tap_translate_text.dart';
import '../../models/chat_message.dart';
import '../../models/curriculum_model.dart';
import '../../providers/curriculum_provider.dart';
import '../../providers/learning_progress_provider.dart';
import '../../providers/user_stats_provider.dart';
import '../../services/api_client.dart';
import '../../services/audio_service.dart';
import '../../services/auth_service.dart';
import '../../services/realtime_voice_service.dart';
import '../../services/speech_service.dart';

typedef RoleplayMessageSender =
    Future<Map<String, dynamic>> Function({
      required String scenario,
      required String userMessage,
      required List<String> missionWords,
      required List<Map<String, String>> history,
    });

final roleplayMessageSenderProvider = Provider<RoleplayMessageSender>(
  (ref) => ApiClient.sendRoleplayMessage,
);

final realtimeVoiceClientProvider = Provider<RealtimeVoiceClient Function()>(
  (ref) => createRealtimeVoiceClient,
);

class AiRoleplayScreen extends ConsumerStatefulWidget {
  const AiRoleplayScreen({super.key});

  @override
  ConsumerState<AiRoleplayScreen> createState() => _AiRoleplayScreenState();
}

class _AiRoleplayScreenState extends ConsumerState<AiRoleplayScreen> {
  final _textController = TextEditingController();
  final _inputFocus = FocusNode();
  final _scrollController = ScrollController();
  final _completedMissionWords = <String>{};
  final _messages = <ChatMessage>[];
  late _RoleplaySession _session;
  List<String> _hints = [];
  int _sessionVersion = 0;
  bool _rewardClaimed = false;
  bool _isRecording = false;
  bool _micBusy = false;
  bool _showTextInput = false;
  bool _isLoadingAi = false;
  String _liveSpokenText = '';
  String? _speechError;
  String? _chatError;
  ChatMessage? _failedMessage;
  late final RealtimeVoiceClient _realtime;
  int _callVersion = 0;
  bool _callActive = false;
  bool _callMuted = false;
  String _callStatus = 'connecting';
  String? _callError;
  final _realtimeMessageIds = <String>{};

  @override
  void initState() {
    super.initState();
    _realtime = ref.read(realtimeVoiceClientProvider)();
    _resetSession(
      _resolveSession(
        ref.read(curriculumProvider),
        ref.read(userStatsProvider).activeLessonId,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tabs keep their state in an IndexedStack. A hidden tab must release the
    // shared microphone so another exercise can use it safely.
    if (!TickerMode.valuesOf(context).enabled && _isRecording) {
      _isRecording = false;
      _micBusy = false;
      _liveSpokenText = '';
      SpeechService().cancelListening();
    }
    if (!TickerMode.valuesOf(context).enabled && _callActive) _stopCall();
  }

  _RoleplaySession _resolveSession(
    CurriculumModel? curriculum,
    String activeLessonId,
  ) {
    final nodes =
        curriculum?.units
            .expand((unit) => unit.nodes)
            .where((node) => node.type == 'lesson' || node.type == 'checkpoint')
            .toList() ??
        <CurriculumNode>[];
    CurriculumNode? active;
    for (final node in nodes) {
      if (node.isActive) {
        active = node;
        break;
      }
    }
    if (active == null) {
      for (final node in nodes) {
        if (node.id == activeLessonId) {
          active = node;
          break;
        }
      }
    }
    active ??= nodes.where((node) => !node.isCompleted).firstOrNull;
    active ??= nodes.firstOrNull;
    final scenario = active?.roleplayScenario;
    final words =
        <String>[
              ...?scenario?.missionWords,
              if (scenario == null || scenario.missionWords.isEmpty)
                ...?active?.vocabList.take(3).map((word) => word.word),
            ]
            .map((word) => word.trim())
            .where((word) => word.isNotEmpty)
            .toSet()
            .toList();
    if (words.isEmpty) words.addAll(['hello', 'thank you']);
    final title = scenario?.scenarioTitle.trim();
    final opening = scenario?.aiOpeningMessage.trim();
    final hints = scenario?.suggestedHints
        .map((hint) => hint.trim())
        .where((hint) => hint.isNotEmpty)
        .toList();
    return _RoleplaySession(
      id: '${active?.id ?? 'general'}|${title ?? ''}|${words.map(_normalize).join('|')}',
      title: title != null && title.isNotEmpty
          ? title
          : active?.title ?? 'Làm quen cùng Capy',
      role: scenario?.aiRole.trim().isNotEmpty == true
          ? scenario!.aiRole
          : 'Bạn luyện nói',
      opening: opening != null && opening.isNotEmpty
          ? opening
          : "Hi! I'm Capy, your English practice partner. Tell me about your day.",
      words: words,
      hints: hints?.isNotEmpty == true
          ? hints!
          : ['Hello! How are you today?', 'Thank you for helping me practice.'],
      level: curriculum?.level ?? 'A1',
    );
  }

  void _resetSession(_RoleplaySession session) {
    _stopCall();
    _callError = null;
    final wasRecording = _isRecording;
    _sessionVersion++;
    _session = session;
    _hints = List.of(session.hints);
    _completedMissionWords.clear();
    _messages
      ..clear()
      ..add(
        ChatMessage(
          id: 'welcome-${session.id}',
          isUser: false,
          text: session.opening,
        ),
      );
    _isLoadingAi = false;
    _isRecording = false;
    _micBusy = false;
    _rewardClaimed = false;
    _liveSpokenText = '';
    _speechError = null;
    _chatError = null;
    _failedMessage = null;
    if (wasRecording) SpeechService().cancelListening();
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  @override
  void dispose() {
    _sessionVersion++;
    _stopCall();
    SpeechService().cancelListening();
    AudioService().stop();
    _textController.dispose();
    _inputFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  List<String> _matchMissionWords(String text) {
    final normalizedText = ' ${_normalize(text)} ';
    return _session.words
        .where((word) {
          final normalizedWord = _normalize(word);
          return normalizedWord.isNotEmpty &&
              normalizedText.contains(' $normalizedWord ');
        })
        .map(_normalize)
        .toList();
  }

  Future<void> _claimMissionReward(int version) async {
    final complete = _session.words.every(
      (word) => _completedMissionWords.contains(_normalize(word)),
    );
    if (!complete || _rewardClaimed) return;
    _rewardClaimed = true;
    final claimed = await ref
        .read(userStatsProvider.notifier)
        .claimRoleplayReward(_session.id);
    if (!mounted || version != _sessionVersion || !claimed) return;
    HapticFeedback.mediumImpact();
    if (!_callActive) AudioService().playSuccessChime();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Hoàn thành nhiệm vụ! Bạn nhận được 20 kim cương và 25 XP.',
        ),
      ),
    );
  }

  /// Invalidates callbacks before releasing media, including a pending start.
  void _stopCall() {
    _callVersion++;
    _callActive = false;
    _callMuted = false;
    _callStatus = 'ended';
    _realtimeMessageIds.clear();
    _realtime.stop();
  }

  Future<void> _startCall() async {
    if (_callActive ||
        _isLoadingAi ||
        _isRecording ||
        _micBusy ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final version = ++_callVersion;
    final lessonVersion = _sessionVersion;
    final session = _session;
    _inputFocus.unfocus();
    setState(() {
      _callActive = true;
      _callMuted = false;
      _callStatus = 'connecting';
      _callError = null;
      _speechError = null;
      _showTextInput = false;
    });
    try {
      await SpeechService().cancelListening();
      await AudioService().stop();
      if (!mounted || version != _callVersion) return;
      await _realtime.start(
        {
          'baseUrl': ApiClient.baseUrl,
          'scenario': session.title,
          'role': session.role,
          'level': session.level,
          'missionWords': session.words,
          'opening': session.opening,
        },
        (event) {
          if (!mounted ||
              version != _callVersion ||
              lessonVersion != _sessionVersion) {
            return;
          }
          switch (event['type']) {
            case 'status':
              final status = event['status'] as String?;
              if (status == 'ended') {
                setState(_stopCall);
              } else if (status != null) {
                setState(() => _callStatus = status);
              }
            case 'error':
              setState(() {
                _stopCall();
                _callError =
                    event['message'] as String? ??
                    'Cuộc gọi bị gián đoạn. Hãy thử kết nối lại.';
              });
            case 'transcript':
              final id = event['id'] as String?;
              final text = (event['text'] as String? ?? '').trim();
              final isUser = event['isUser'] == true;
              if (id == null ||
                  text.isEmpty ||
                  !_realtimeMessageIds.add('${isUser ? 'user' : 'ai'}:$id')) {
                return;
              }
              final matched = isUser ? _matchMissionWords(text) : <String>[];
              setState(() {
                if (!isUser &&
                    _messages.length == 1 &&
                    _messages.single.id == 'welcome-${_session.id}') {
                  _messages.clear();
                }
                _messages.add(
                  ChatMessage(
                    id: 'live-$version-$id',
                    isUser: isUser,
                    text: text,
                    isSpoken: isUser,
                    matchedMissionWords: matched,
                  ),
                );
                _completedMissionWords.addAll(matched);
              });
              _scrollToBottom();
              _claimMissionReward(lessonVersion);
          }
        },
      );
    } catch (_) {
      if (!mounted || version != _callVersion) return;
      setState(() {
        _stopCall();
        _callError =
            'Chưa kết nối được cuộc gọi. Hãy thử lại hoặc luyện từng câu.';
      });
    }
  }

  Widget _buildCallControls() {
    final status = _callMuted
        ? 'Micro đang tắt'
        : switch (_callStatus) {
            'connecting' => 'Đang kết nối với Capy…',
            'speaking' => 'Capy đang nói · Bạn có thể ngắt lời',
            'thinking' => 'Capy đang chuẩn bị trả lời…',
            _ => 'Capy đang nghe · Cứ nói tự nhiên nhé',
          };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.cardBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              status,
              key: const Key('realtime-status'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.textMedium),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Semantics(
                toggled: _callMuted,
                child: IconButton.outlined(
                  tooltip: _callMuted ? 'Bật micro' : 'Tắt micro',
                  onPressed: _callStatus == 'connecting'
                      ? null
                      : () {
                          setState(() => _callMuted = !_callMuted);
                          _realtime.setMuted(_callMuted);
                        },
                  icon: Icon(
                    _callMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('realtime-end'),
                  onPressed: () => setState(_stopCall),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.red,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: const Icon(Icons.call_end_rounded),
                  label: Text(
                    _callStatus == 'connecting' ? 'Hủy kết nối' : 'Kết thúc',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _sendMessage(String text, {bool isSpoken = false}) async {
    final cleanText = text.trim();
    if (!mounted ||
        cleanText.isEmpty ||
        _isLoadingAi ||
        _isRecording ||
        _callActive) {
      return;
    }
    final matched = _matchMissionWords(cleanText);
    final message = ChatMessage(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      isUser: true,
      text: cleanText,
      isSpoken: isSpoken,
      matchedMissionWords: matched,
    );
    _textController.clear();
    setState(() {
      _messages.add(message);
      _completedMissionWords.addAll(matched);
      _chatError = null;
      _failedMessage = null;
      _isLoadingAi = true;
    });
    _scrollToBottom();
    await _requestReply(message);
  }

  Future<void> _requestReply(ChatMessage message) async {
    final version = _sessionVersion;
    final session = _session;
    try {
      final accountScope = await AuthService.getUserStoragePrefix();
      if (!mounted || version != _sessionVersion) return;
      final response = await ref.read(roleplayMessageSenderProvider)(
        scenario: '${session.title} — ${session.role}',
        userMessage: message.text,
        missionWords: List.of(session.words),
        history: _messages
            .map(
              (item) => {
                'role': item.isUser ? 'user' : 'model',
                'content': item.text,
              },
            )
            .toList(),
      );
      if (!mounted || version != _sessionVersion) return;
      if (response['is_demo'] == true) {
        throw const RoleplayException(
          'Chưa kết nối được AI thật. Kiểm tra cấu hình AI rồi nhấn Thử lại.',
        );
      }
      final reply = response['ai_reply'];
      if (reply is! String || reply.trim().isEmpty) {
        throw const FormatException('Empty roleplay reply');
      }
      GrammarFeedback? feedback;
      final rawFeedback = response['grammar_feedback'];
      if (rawFeedback is Map && rawFeedback['has_error'] == true) {
        feedback = GrammarFeedback.fromJson(
          Map<String, dynamic>.from(rawFeedback),
        );
      }
      final rawHints = response['suggested_hints'];
      final hints = rawHints is List
          ? rawHints
                .whereType<String>()
                .map((hint) => hint.trim())
                .where((hint) => hint.isNotEmpty)
                .toList()
          : <String>[];
      setState(() {
        final index = _messages.indexWhere((item) => item.id == message.id);
        if (index >= 0 && feedback != null) {
          _messages[index] = ChatMessage(
            id: message.id,
            isUser: true,
            text: message.text,
            timestamp: message.timestamp,
            isSpoken: message.isSpoken,
            matchedMissionWords: message.matchedMissionWords,
            grammarFeedback: feedback,
          );
        }
        _messages.add(
          ChatMessage(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            isUser: false,
            text: reply.trim(),
          ),
        );
        if (hints.isNotEmpty) _hints = hints;
        _isLoadingAi = false;
      });
      _scrollToBottom();
      if (feedback != null && feedback.correctedSentence.trim().isNotEmpty &&
          accountScope == await AuthService.getUserStoragePrefix() &&
          mounted && version == _sessionVersion) {
        try {
          await ref.read(learningProgressProvider.notifier).addMistake(
            source: 'Hội thoại', original: message.text,
            corrected: feedback.correctedSentence,
            explanation: feedback.explanation,
          );
        } catch (_) {
          // The notebook exposes storage failures without discarding the reply.
        }
      }
      if (!mounted || version != _sessionVersion ||
          accountScope != await AuthService.getUserStoragePrefix()) return;
      await _claimMissionReward(version);
    } catch (error) {
      if (!mounted || version != _sessionVersion) return;
      setState(() {
        _isLoadingAi = false;
        _chatError = error is RoleplayException
            ? error.message
            : 'Chưa nhận được phản hồi. Câu trả lời của bạn vẫn được giữ lại.';
        _failedMessage = message;
      });
    }
  }

  void _retryReply() {
    final message = _failedMessage;
    if (message == null ||
        _isLoadingAi ||
        _callActive ||
        _isRecording ||
        _micBusy) {
      return;
    }
    setState(() {
      _isLoadingAi = true;
      _chatError = null;
      _failedMessage = null;
    });
    _requestReply(message);
  }

  void _insertHint(String hint) {
    if (_isLoadingAi || _isRecording || _callActive) return;
    setState(() => _showTextInput = true);
    _textController.value = TextEditingValue(
      text: hint,
      selection: TextSelection.collapsed(offset: hint.length),
    );
    _inputFocus.requestFocus();
  }

  void _showHints() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Một chút gợi ý',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text('Chọn một câu, sửa theo ý bạn rồi gửi cho Capy.'),
              const SizedBox(height: 16),
              for (final hint in _hints)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.cardBorder),
                    ),
                    title: Text(hint),
                    trailing: const Icon(Icons.north_west_rounded, size: 20),
                    onTap: _isLoadingAi || _isRecording
                        ? null
                        : () {
                            Navigator.of(sheetContext).pop();
                            _insertHint(hint);
                          },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final curriculum = ref.watch(curriculumProvider);
    final activeId = ref.watch(
      userStatsProvider.select((stats) => stats.activeLessonId),
    );
    final session = _resolveSession(curriculum, activeId);
    if (session.id != _session.id) _resetSession(session);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final readableHeight =
                constraints.maxHeight /
                MediaQuery.textScalerOf(context).scale(1);
            final compact = readableHeight < 420;
            final spacious =
                readableHeight >= 650 &&
                MediaQuery.viewInsetsOf(context).bottom == 0;
            return Column(
              children: [
                if (spacious)
                  const SectionHeading(
                    eyebrow: 'THỬ NÓI, ĐỪNG NGẠI SAI',
                    title: 'Trò chuyện cùng Capy',
                    subtitle: 'Mỗi cuộc trò chuyện, thêm một chút tự tin.',
                    icon: Icons.forum_outlined,
                  ),
                if (!compact) _buildConversationHeader(),
                _buildMission(spacious, compact: compact),
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) =>
                        _buildMessageItem(_messages[index]),
                  ),
                ),
                if (_isLoadingAi)
                  Semantics(
                    liveRegion: true,
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Capy đang soạn câu trả lời…',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textMedium,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_chatError != null) _buildError(),
                if (spacious && !_showTextInput && !_callActive)
                  _buildQuickSuggestions(),
                if (_callActive)
                  _buildCallControls()
                else
                  _buildBottomControls(compact: compact),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildConversationHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.yellowLight,
            borderRadius: BorderRadius.circular(15),
          ),
          child: const ExcludeSemantics(
            child: CapyMascotWidget(size: 36, animate: false),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _session.title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.forest,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Trình độ ${_session.level} · ${_session.role}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMedium,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Nghe câu gần nhất của Capy',
          onPressed: _callActive
              ? null
              : () => AudioService().speak(
                  _messages.lastWhere((message) => !message.isUser).text,
                ),
          icon: const Icon(Icons.volume_up_outlined, color: AppColors.green),
        ),
      ],
    ),
  );

  Widget _buildMission(bool expanded, {bool compact = false}) {
    final completed = _session.words
        .where((word) => _completedMissionWords.contains(_normalize(word)))
        .length;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.yellowLight,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.yellow.withValues(alpha: .35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                completed == _session.words.length
                    ? Icons.task_alt_rounded
                    : Icons.track_changes_rounded,
                size: 19,
                color: AppColors.orangeShadow,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  completed == _session.words.length
                      ? 'Nhiệm vụ hoàn thành'
                      : 'Dùng các từ trong câu trả lời',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                liveRegion: true,
                label: 'Đã dùng $completed trên ${_session.words.length} từ',
                child: Text(
                  '$completed/${_session.words.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.orangeShadow,
                  ),
                ),
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 10),
            if (expanded)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final word in _session.words)
                    Text(
                      '${_completedMissionWords.contains(_normalize(word)) ? '✓ ' : ''}$word',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _completedMissionWords.contains(_normalize(word))
                            ? AppColors.greenShadow
                            : AppColors.orangeShadow,
                      ),
                    ),
                ],
              )
            else
              Text(
                _session.words.join(' · '),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.orangeShadow,
                ),
              ),
            const SizedBox(height: 10),
            DuoProgressBar(
              progress: completed / _session.words.length,
              progressColor: AppColors.orange,
              backgroundColor: AppColors.orangeLight,
              height: 5,
            ),
          ],
        ],
      ),
    );
  }

  String _timeOf(ChatMessage message) =>
      '${message.timestamp.hour.toString().padLeft(2, '0')}:${message.timestamp.minute.toString().padLeft(2, '0')}';

  Widget _buildMessageItem(ChatMessage message) {
    final isUser = message.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: EdgeInsets.only(
          left: isUser ? 32 : 0,
          right: isUser ? 0 : 20,
          bottom: 18,
        ),
        child: Column(
          crossAxisAlignment: isUser
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 4, bottom: 6),
              child: Text(
                '${isUser ? 'Bạn' : 'Capy'} · ${_timeOf(message)}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textMedium,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isUser ? AppColors.green : AppColors.surface,
                border: isUser ? null : Border.all(color: AppColors.cardBorder),
                borderRadius: BorderRadius.circular(20).copyWith(
                  bottomRight: isUser ? const Radius.circular(6) : null,
                  bottomLeft: isUser ? null : const Radius.circular(6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TapTranslateText(
                    message.text,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: isUser ? Colors.white : AppColors.textDark,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (message.isSpoken) ...[
                    const SizedBox(height: 8),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.mic_none_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Đã gửi bằng giọng nói',
                          style: TextStyle(fontSize: 11, color: Colors.white),
                        ),
                      ],
                    ),
                  ],
                  if (!isUser)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          onPressed: _callActive
                              ? null
                              : () => AudioService().speak(message.text),
                          icon: const Icon(Icons.volume_up_outlined, size: 18),
                          label: const Text('Nghe câu'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => showTapWordTranslationPopup(
                            context,
                            message.text,
                          ),
                          icon: const Icon(Icons.translate_rounded, size: 18),
                          label: const Text('Dịch nghĩa'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (message.grammarFeedback != null)
              _buildFeedback(message.grammarFeedback!),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedback(GrammarFeedback feedback) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.purpleLight,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(
              Icons.tips_and_updates_outlined,
              size: 17,
              color: AppColors.purpleShadow,
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Một cách nói tự nhiên hơn',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.purpleShadow,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          feedback.correctedSentence,
          style: const TextStyle(
            fontSize: 14,
            height: 1.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (feedback.explanation.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            feedback.explanation,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textMedium,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _buildError() => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.redLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _chatError!,
              style: const TextStyle(fontSize: 12, color: AppColors.redShadow),
            ),
          ),
          TextButton(
            onPressed: _isLoadingAi || _callActive || _isRecording || _micBusy
                ? null
                : _retryReply,
            child: const Text('Thử lại'),
          ),
        ],
      ),
    ),
  );

  Widget _buildQuickSuggestions() => SizedBox(
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      itemCount: _hints.length,
      separatorBuilder: (_, index) => const SizedBox(width: 8),
      itemBuilder: (context, index) => OutlinedButton.icon(
        onPressed: _isLoadingAi || _isRecording
            ? null
            : () => _insertHint(_hints[index]),
        icon: const Icon(Icons.north_west_rounded, size: 15),
        label: Text(_hints[index], style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.cardBorder),
        ),
      ),
    ),
  );

  void _submitSpokenText(String rawText) {
    if (!mounted || !_isRecording) return;
    final text = rawText.trim();
    setState(() {
      _isRecording = false;
      _liveSpokenText = '';
      _speechError = text.isEmpty
          ? 'Chưa nghe rõ. Thử nói lại hoặc nhập câu trả lời nhé.'
          : null;
    });
    if (text.isNotEmpty) _sendMessage(text, isSpoken: true);
  }

  Future<void> _toggleRoleplayMic() async {
    if (_isLoadingAi || _micBusy || !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final version = _sessionVersion;
    final stopping = _isRecording;
    HapticFeedback.selectionClick();
    _inputFocus.unfocus();
    setState(() {
      _micBusy = true;
      if (!stopping) {
        _isRecording = true;
        _speechError = null;
        _liveSpokenText = '';
      }
    });
    try {
      if (stopping) {
        await SpeechService().stopListening();
        if (mounted && version == _sessionVersion && _isRecording) {
          _submitSpokenText(_liveSpokenText);
        }
      } else {
        await AudioService().stop();
        if (!mounted || version != _sessionVersion || !_isRecording) return;
        final started = await SpeechService().startListening(
          preferredLocalePrefix: 'en',
          onResult: (words, isFinal) {
            if (!mounted || version != _sessionVersion || !_isRecording) return;
            setState(() => _liveSpokenText = words);
            if (isFinal && words.trim().isNotEmpty) _submitSpokenText(words);
          },
          onStatus: (status) {
            if (!mounted || version != _sessionVersion) return;
            if ((status == 'done' || status == 'notListening') &&
                _isRecording) {
              _submitSpokenText(_liveSpokenText);
            }
          },
          onError: (_) {
            if (!mounted || version != _sessionVersion || !_isRecording) return;
            setState(() {
              _isRecording = false;
              _speechError =
                  'Không nhận được giọng nói. Thử lại hoặc chuyển sang nhập chữ nhé.';
            });
          },
        );
        if (mounted && !TickerMode.valuesOf(context).enabled) {
          await SpeechService().cancelListening();
          return;
        }
        if (!started && mounted && version == _sessionVersion) {
          setState(() {
            _isRecording = false;
            _speechError =
                'Hãy cấp quyền micro trong cài đặt thiết bị, hoặc dùng bàn phím để tiếp tục.';
          });
        }
      }
    } catch (_) {
      if (mounted && version == _sessionVersion) {
        setState(() {
          _isRecording = false;
          _speechError =
              'Micro chưa sẵn sàng. Bạn vẫn có thể nhập câu trả lời.';
        });
      }
    } finally {
      if (mounted && version == _sessionVersion) {
        setState(() => _micBusy = false);
      }
    }
  }

  Widget _buildBottomControls({bool compact = false}) => Container(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
    decoration: const BoxDecoration(
      color: AppColors.surface,
      border: Border(top: BorderSide(color: AppColors.cardBorder)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_realtime.supported) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('realtime-start'),
              onPressed: _isLoadingAi || _isRecording || _micBusy
                  ? null
                  : _startCall,
              icon: const Icon(Icons.headset_mic_outlined),
              label: const Text('Nói chuyện trực tiếp'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.green,
                minimumSize: const Size(0, 48),
                side: const BorderSide(color: AppColors.green),
              ),
            ),
          ),
          if (!compact)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Trò chuyện bằng giọng nói với AI, không cần bấm gửi.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textMedium),
              ),
            ),
          const SizedBox(height: 10),
        ],
        if (_callError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _callError!,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.redShadow,
                ),
              ),
            ),
          ),
        if (_isRecording || _speechError != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _speechError ??
                    (_liveSpokenText.isEmpty
                        ? 'Đang lắng nghe tiếng Anh của bạn…'
                        : _liveSpokenText),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: _speechError != null
                      ? AppColors.redShadow
                      : AppColors.purpleShadow,
                ),
              ),
            ),
          ),
        if (_showTextInput) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('roleplay-message-input'),
                  controller: _textController,
                  focusNode: _inputFocus,
                  enabled: !_isLoadingAi && !_isRecording && !_micBusy,
                  minLines: 1,
                  maxLines: compact ? 1 : 3,
                  textInputAction: TextInputAction.send,
                  decoration: InputDecoration(
                    labelText: 'Câu trả lời bằng tiếng Anh',
                    hintText: 'Viết điều bạn muốn nói…',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    suffixIcon: compact
                        ? IconButton(
                            tooltip: 'Ẩn bàn phím',
                            onPressed: () {
                              _inputFocus.unfocus();
                              setState(() => _showTextInput = false);
                            },
                            icon: const Icon(Icons.keyboard_hide_rounded),
                          )
                        : null,
                  ),
                  onSubmitted: (value) => _sendMessage(value),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _textController,
                builder: (context, value, _) => IconButton.filled(
                  key: const Key('roleplay-send-button'),
                  tooltip: 'Gửi câu trả lời',
                  onPressed:
                      _isLoadingAi ||
                          _isRecording ||
                          _micBusy ||
                          value.text.trim().isEmpty
                      ? null
                      : () => _sendMessage(value.text),
                  icon: const Icon(Icons.arrow_upward_rounded),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (!compact || !_showTextInput)
          Row(
            children: [
              IconButton(
                tooltip: 'Gợi ý câu trả lời',
                onPressed: _showHints,
                icon: const Icon(
                  Icons.lightbulb_outline_rounded,
                  color: AppColors.orangeShadow,
                ),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DuoButton(
                  height: 50,
                  variant: _isRecording
                      ? DuoButtonVariant.red
                      : DuoButtonVariant.purple,
                  icon: _isRecording
                      ? Icons.stop_rounded
                      : Icons.mic_none_rounded,
                  text: _isRecording ? 'Dừng và gửi' : 'Chạm để nói',
                  fontSize: 14,
                  isLoading: _micBusy,
                  onPressed: _isLoadingAi || _micBusy
                      ? null
                      : _toggleRoleplayMic,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: _showTextInput ? 'Ẩn bàn phím' : 'Nhập câu trả lời',
                onPressed: () {
                  setState(() => _showTextInput = !_showTextInput);
                  if (_showTextInput) {
                    _inputFocus.requestFocus();
                  } else {
                    _inputFocus.unfocus();
                  }
                },
                icon: Icon(
                  _showTextInput
                      ? Icons.keyboard_hide_rounded
                      : Icons.keyboard_alt_outlined,
                  color: AppColors.textMedium,
                ),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
            ],
          ),
      ],
    ),
  );
}

class _RoleplaySession {
  final String id;
  final String title;
  final String role;
  final String opening;
  final List<String> words;
  final List<String> hints;
  final String level;

  const _RoleplaySession({
    required this.id,
    required this.title,
    required this.role,
    required this.opening,
    required this.words,
    required this.hints,
    required this.level,
  });
}
