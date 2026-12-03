import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/communication_challenge.dart';
import '../services/auth_service.dart';

class ChallengeHistoryState {
  final List<ChallengeAttempt> attempts;
  final bool isLoading;
  final String? error;
  const ChallengeHistoryState({
    this.attempts = const [],
    this.isLoading = false,
    this.error,
  });
}

class ChallengeHistoryNotifier extends Notifier<ChallengeHistoryState> {
  String? _scope;
  int _version = 0;
  bool _disposed = false;
  bool _readFailed = false;
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  @override
  ChallengeHistoryState build() {
    ref.onDispose(() {
      _disposed = true;
      _version++;
    });
    _loading = _load(++_version);
    return const ChallengeHistoryState(isLoading: true);
  }

  Future<void> reloadForCurrentUser() {
    if (_disposed) return Future.value();
    state = const ChallengeHistoryState(isLoading: true);
    return _loading = _load(++_version);
  }

  Future<void> _load(int version) async {
    try {
      final scope = await AuthService.getUserStoragePrefix();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('${scope}challenge_attempts_v1');
      final attempts = <ChallengeAttempt>[];
      if (raw != null) {
        for (final item in jsonDecode(raw) as List) {
          try {
            attempts.add(
              ChallengeAttempt.fromJson(Map<String, dynamic>.from(item as Map)),
            );
          } catch (_) {
            /* Preserve other readable attempts. */
          }
        }
      }
      final currentScope = await AuthService.getUserStoragePrefix();
      if (_disposed || version != _version || scope != currentScope) return;
      _scope = scope;
      _readFailed = false;
      state = ChallengeHistoryState(attempts: attempts);
    } catch (_) {
      if (!_disposed && version == _version) {
        _readFailed = true;
        state = const ChallengeHistoryState(
          error: 'Chưa đọc được lịch sử thử thách. Hãy thử tải lại.',
        );
      }
    }
  }

  Future<void> save(ChallengeAttempt attempt, {required String accountScope}) {
    final version = _version;
    final write = _writes.then((_) async {
      await _loading;
      if (_disposed ||
          version != _version ||
          accountScope != await AuthService.getUserStoragePrefix())
        return;
      if (_scope != accountScope) await reloadForCurrentUser();
      final currentScope = await AuthService.getUserStoragePrefix();
      if (_disposed || _scope != accountScope || currentScope != accountScope)
        return;
      if (_readFailed) throw StateError('Load challenge history before saving');
      final attempts = [
        attempt,
        ...state.attempts.where((item) => item.id != attempt.id),
      ].take(40).toList();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          '${accountScope}challenge_attempts_v1',
          jsonEncode(attempts.map((item) => item.toJson()).toList()),
        );
        final stillScope = await AuthService.getUserStoragePrefix();
        if (!_disposed &&
            accountScope == _scope &&
            accountScope == stillScope) {
          state = ChallengeHistoryState(attempts: attempts);
        }
      } catch (_) {
        if (!_disposed && accountScope == _scope) {
          state = ChallengeHistoryState(
            attempts: state.attempts,
            error: 'Chưa lưu được kết quả. Hãy thử lưu lại.',
          );
        }
        rethrow;
      }
    });
    _writes = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace stack) {},
    );
    return write;
  }
}

final challengeHistoryProvider =
    NotifierProvider<ChallengeHistoryNotifier, ChallengeHistoryState>(
      ChallengeHistoryNotifier.new,
    );
