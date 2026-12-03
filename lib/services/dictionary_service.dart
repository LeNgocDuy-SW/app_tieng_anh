import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class DictionaryEntry {
  final String word;
  final String ipa;
  final String? audioUrl;
  final String? partOfSpeech;
  final String? definition;
  final String? example;
  final List<String> synonyms;
  final List<String> antonyms;

  const DictionaryEntry({
    required this.word,
    required this.ipa,
    this.audioUrl,
    this.partOfSpeech,
    this.definition,
    this.example,
    this.synonyms = const [],
    this.antonyms = const [],
  });

  Map<String, dynamic> toJson() => {
        'word': word,
        'ipa': ipa,
        'audioUrl': audioUrl,
        'partOfSpeech': partOfSpeech,
        'definition': definition,
        'example': example,
        'synonyms': synonyms,
        'antonyms': antonyms,
      };

  factory DictionaryEntry.fromCacheJson(Map<String, dynamic> map) {
    return DictionaryEntry(
      word: (map['word'] ?? '').toString(),
      ipa: (map['ipa'] ?? '').toString(),
      audioUrl: map['audioUrl'] as String?,
      partOfSpeech: map['partOfSpeech'] as String?,
      definition: map['definition'] as String?,
      example: map['example'] as String?,
      synonyms: List<String>.from(map['synonyms'] ?? const []),
      antonyms: List<String>.from(map['antonyms'] ?? const []),
    );
  }

  /// Parse response entry from Free Dictionary API (`entries/en/<word>`)
  factory DictionaryEntry.fromApiJson(Map<String, dynamic> json) {
    final word = (json['word'] ?? '').toString().trim();

    String ipa = (json['phonetic'] ?? '').toString().trim();
    String? audioUrl;

    final phonetics = json['phonetics'] as List<dynamic>? ?? const [];
    for (final p in phonetics) {
      if (p is! Map<String, dynamic>) continue;
      final text = (p['text'] ?? '').toString().trim();
      if (ipa.isEmpty && text.isNotEmpty) {
        ipa = text;
      }
      var audio = (p['audio'] ?? '').toString().trim();
      if (audio.isNotEmpty) {
        if (audio.startsWith('//')) {
          audio = 'https:$audio';
        }
        // Prefer US native pronunciation when multiple audio files exist
        if (audioUrl == null || audio.toLowerCase().contains('-us.mp3')) {
          audioUrl = audio;
        }
      }
    }

    String? partOfSpeech;
    String? definition;
    String? example;
    final Set<String> synonyms = {};
    final Set<String> antonyms = {};

    final meanings = json['meanings'] as List<dynamic>? ?? const [];
    for (final m in meanings) {
      if (m is! Map<String, dynamic>) continue;
      final pos = (m['partOfSpeech'] ?? '').toString().trim();
      if (partOfSpeech == null && pos.isNotEmpty) {
        partOfSpeech = pos;
      }

      for (final s in (m['synonyms'] as List<dynamic>? ?? const [])) {
        final clean = s.toString().trim();
        if (clean.isNotEmpty && synonyms.length < 4) synonyms.add(clean);
      }
      for (final a in (m['antonyms'] as List<dynamic>? ?? const [])) {
        final clean = a.toString().trim();
        if (clean.isNotEmpty && antonyms.length < 4) antonyms.add(clean);
      }

      final defs = m['definitions'] as List<dynamic>? ?? const [];
      for (final d in defs) {
        if (d is! Map<String, dynamic>) continue;
        final defText = (d['definition'] ?? '').toString().trim();
        final exText = (d['example'] ?? '').toString().trim();
        if (definition == null && defText.isNotEmpty) {
          definition = defText;
        }
        if (example == null && exText.isNotEmpty) {
          example = exText;
        }
        for (final s in (d['synonyms'] as List<dynamic>? ?? const [])) {
          final clean = s.toString().trim();
          if (clean.isNotEmpty && synonyms.length < 4) synonyms.add(clean);
        }
        for (final a in (d['antonyms'] as List<dynamic>? ?? const [])) {
          final clean = a.toString().trim();
          if (clean.isNotEmpty && antonyms.length < 4) antonyms.add(clean);
        }
      }
    }

    return DictionaryEntry(
      word: word,
      ipa: ipa,
      audioUrl: audioUrl,
      partOfSpeech: partOfSpeech,
      definition: definition,
      example: example,
      synonyms: synonyms.toList(),
      antonyms: antonyms.toList(),
    );
  }
}

/// Fetches phonetic IPA, native audio MP3 URLs, English definitions,
/// synonyms, antonyms, and examples from Free Dictionary API with local caching.
class DictionaryService {
  static const String _cachePrefix = 'dict_cache_v1_';
  static const String _transCachePrefix = 'qtrans_v1_';
  static final Map<String, DictionaryEntry?> _memoryCache = {};
  static final Map<String, String> _quickTransCache = {};

  static const Map<String, String> _coreEnToViGlossary = {
    'hello': 'xin chào',
    'hi': 'chào',
    'good': 'tốt',
    'morning': 'buổi sáng',
    'afternoon': 'buổi chiều',
    'evening': 'buổi tối',
    'night': 'ban đêm',
    'today': 'hôm nay',
    'tonight': 'tối nay',
    'tomorrow': 'ngày mai',
    'yesterday': 'hôm qua',
    'please': 'làm ơn / vui lòng',
    'thank': 'cảm ơn',
    'thanks': 'cảm ơn',
    'sorry': 'xin lỗi',
    'yes': 'có / vâng',
    'no': 'không',
    'i': 'tôi',
    'you': 'bạn',
    'we': 'chúng ta',
    'they': 'họ',
    'he': 'anh ấy',
    'she': 'cô ấy',
    'it': 'nó',
    'my': 'của tôi',
    'your': 'của bạn',
    'our': 'của chúng ta',
    'this': 'này',
    'that': 'kia',
    'here': 'ở đây',
    'there': 'ở kia',
    'where': 'ở đâu',
    'when': 'khi nào',
    'what': 'cái gì',
    'who': 'ai',
    'why': 'tại sao',
    'how': 'như thế nào',
    'can': 'có thể',
    'would': 'muốn / sẽ',
    'like': 'thích',
    'want': 'muốn',
    'need': 'cần',
    'have': 'có',
    'has': 'có',
    'am': 'là',
    'is': 'là',
    'are': 'là',
    'let': 'hãy / để',
    'us': 'chúng ta',
    'start': 'bắt đầu',
    'begin': 'bắt đầu',
    'work': 'làm việc',
    'working': 'đang làm việc',
    'team': 'nhóm',
    'meeting': 'cuộc họp',
    'daily': 'hàng ngày',
    'sync': 'đồng bộ',
    'standup': 'họp đứng',
    'sprint': 'chu kỳ Sprint',
    'progress': 'tiến độ',
    'blocker': 'điểm nghẽn',
    'resolve': 'giải quyết',
    'resolved': 'đã giải quyết',
    'review': 'đánh giá / xem lại',
    'retrospective': 'họp tổng kết',
    'task': 'nhiệm vụ',
    'tasks': 'các nhiệm vụ',
    'project': 'dự án',
    'code': 'mã nguồn',
    'feature': 'tính năng',
    'user': 'người dùng',
    'profile': 'hồ sơ',
    'table': 'cái bàn',
    'book': 'đặt trước / quyển sách',
    'coffee': 'cà phê',
    'water': 'nước',
    'food': 'đồ ăn',
    'airport': 'sân bay',
    'flight': 'chuyến bay',
    'flying': 'bay',
    'window': 'cửa sổ',
    'seat': 'chỗ ngồi',
    'passport': 'hộ chiếu',
    'boarding': 'lên máy bay',
    'pass': 'thẻ / vé',
    'baggage': 'hành lý',
    'luggage': 'hành lý',
    'hotel': 'khách sạn',
    'room': 'phòng',
    'check': 'kiểm tra',
    'ready': 'sẵn sàng',
    'available': 'còn trống / sẵn có',
    'certainly': 'chắc chắn rồi',
    'enjoy': 'tận hưởng',
    'currently': 'hiện tại',
    'authentication': 'xác thực',
    'deployment': 'triển khai',
    'deploy': 'triển khai',
    'merge': 'gộp nhánh',
    'conflict': 'xung đột',
    'burnout': 'kiệt sức',
    'deadline': 'hạn chót',
    'schedule': 'lịch trình',
    'practice': 'luyện tập',
    'learn': 'học',
    'english': 'tiếng Anh',
    'word': 'từ vựng',
    'time': 'thời gian',
    'minute': 'phút',
    'minutes': 'phút',
    'day': 'ngày',
    'week': 'tuần',
    'help': 'giúp đỡ',
    'go': 'đi',
    'come': 'đến',
    'make': 'làm / tạo',
    'take': 'lấy / mang',
    'see': 'xem / thấy',
    'know': 'biết',
    'think': 'nghĩ',
    'say': 'nói',
    'speak': 'nói',
    'listen': 'nghe',
    'read': 'đọc',
    'write': 'viết',
    'eat': 'ăn',
    'drink': 'uống',
    'happy': 'vui vẻ',
    'new': 'mới',
    'old': 'cũ',
    'big': 'lớn',
    'small': 'nhỏ',
    'fast': 'nhanh',
    'slow': 'chậm',
  };

  /// Clean verbose parenthetical explanations so meanings stay short and direct
  static String conciseMeaning(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return text;
    // Strip parenthetical explanations like "(thường 2 tuần)"
    text = text.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    // If multiple clauses separated by semicolon/period/dash, keep the crisp first translation
    for (final sep in [';', ' — ', ' - ', '. ']) {
      final idx = text.indexOf(sep);
      if (idx > 0) {
        text = text.substring(0, idx).trim();
      }
    }
    return text.isNotEmpty ? text : raw.trim();
  }

  /// Translate a tapped English/Vietnamese word concisely (no long definitions or grammar notes)
  static Future<String?> quickTranslateWord(
    String rawWord, {
    bool toVietnamese = true,
  }) async {
    final clean = rawWord
        .trim()
        .replaceAll(RegExp(r'''^[^a-zA-Z0-9\u00C0-\u1EF9]+|[^a-zA-Z0-9\u00C0-\u1EF9']+$'''), '')
        .trim();
    if (clean.isEmpty) return null;

    final lower = clean.toLowerCase();
    final lang = toVietnamese ? 'vi' : 'en';
    final cacheKey = '${lang}_$lower';

    if (_quickTransCache.containsKey(cacheKey)) {
      return _quickTransCache[cacheKey];
    }

    if (toVietnamese && _coreEnToViGlossary.containsKey(lower)) {
      final hit = _coreEnToViGlossary[lower]!;
      _quickTransCache[cacheKey] = hit;
      return hit;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('$_transCachePrefix$cacheKey');
      if (saved != null && saved.trim().isNotEmpty) {
        _quickTransCache[cacheKey] = saved.trim();
        return saved.trim();
      }

      final uri = Uri.parse(
        'https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=$lang&dt=t&q=${Uri.encodeComponent(clean)}',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is List && decoded.isNotEmpty && decoded[0] is List) {
          final firstSeg = (decoded[0] as List).first;
          if (firstSeg is List && firstSeg.isNotEmpty) {
            final translated = conciseMeaning(firstSeg[0].toString());
            if (translated.isNotEmpty) {
              _quickTransCache[cacheKey] = translated;
              await prefs.setString('$_transCachePrefix$cacheKey', translated);
              return translated;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('quickTranslateWord skipped for "$clean": $e');
    }

    return null;
  }

  static String? _normalizeLookupWord(String raw) {
    final cleaned = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z\s\-]'), '');
    if (cleaned.isEmpty) return null;
    // Free Dictionary API works cleanly for single English words; for multi-word phrases, skip noisy 404s
    final tokens = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return null;
    if (tokens.length > 1) return null;
    return tokens.first;
  }

  /// Synchronously check in-memory cache if word was already fetched
  static DictionaryEntry? getCached(String rawWord) {
    final key = _normalizeLookupWord(rawWord);
    if (key == null) return null;
    return _memoryCache[key];
  }

  /// Fetch from memory cache -> SharedPreferences -> Free Dictionary API (`entries/en/<word>`)
  static Future<DictionaryEntry?> lookupWord(
    String rawWord, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final key = _normalizeLookupWord(rawWord);
    if (key == null) return null;

    if (_memoryCache.containsKey(key)) {
      return _memoryCache[key];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedStr = prefs.getString('$_cachePrefix$key');
      if (cachedStr != null && cachedStr.isNotEmpty) {
        final decoded = jsonDecode(cachedStr) as Map<String, dynamic>;
        final entry = DictionaryEntry.fromCacheJson(decoded);
        _memoryCache[key] = entry;
        return entry;
      }

      final uri = Uri.parse(
        'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(key)}',
      );
      final response = await http.get(uri).timeout(timeout);
      if (response.statusCode == 200) {
        final list = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
        if (list.isNotEmpty && list.first is Map<String, dynamic>) {
          final entry = DictionaryEntry.fromApiJson(list.first as Map<String, dynamic>);
          _memoryCache[key] = entry;
          await prefs.setString('$_cachePrefix$key', jsonEncode(entry.toJson()));
          return entry;
        }
      }
    } catch (e) {
      debugPrint('DictionaryService lookup skipped for "$key": $e');
    }

    return null;
  }

  /// Exposed helper for unit tests to clear static memory cache
  @visibleForTesting
  static void clearMemoryCache() {
    _memoryCache.clear();
    _quickTransCache.clear();
  }
}

