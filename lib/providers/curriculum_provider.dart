import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/curriculum_model.dart';
import '../services/curriculum_generator_service.dart';
import 'vocabulary_provider.dart';
import 'user_stats_provider.dart';

class CurriculumNotifier extends Notifier<CurriculumModel?> {
  int _stateVersion = 0;

  @override
  CurriculumModel? build() {
    reloadForCurrentUser(fromBuild: true);
    return null;
  }

  void clearState() {
    _stateVersion++;
    state = null;
    ref.read(vocabularyProvider.notifier).resetToDefaults();
  }

  Future<void> reloadForCurrentUser({bool fromBuild = false}) async {
    final targetVersion = fromBuild ? _stateVersion : ++_stateVersion;
    final saved = await CurriculumGeneratorService.getSavedCurriculum();
    if (_stateVersion != targetVersion) return;
    if (saved != null) {
      final stats = ref.read(userStatsProvider);
      final updatedUnits = <CurriculumUnit>[];
      bool foundActive = false;

      for (final unit in saved.units) {
        final updatedNodes = unit.nodes.map((node) {
          final isDone = node.isCompleted || stats.completedLessonIds.contains(node.id);
          if (isDone) {
            return node.copyWith(isCompleted: true, isActive: false);
          }
          if (!foundActive && (node.type == 'lesson' || node.type == 'checkpoint')) {
            if (node.isActive || stats.activeLessonId == node.id) {
              foundActive = true;
              return node.copyWith(isActive: true);
            }
          }
          return node.copyWith(isActive: false);
        }).toList();
        updatedUnits.add(unit.copyWith(nodes: updatedNodes));
      }

      if (!foundActive) {
        for (int u = 0; u < updatedUnits.length; u++) {
          final nodes = updatedUnits[u].nodes.map((n) => n.copyWith()).toList();
          for (int i = 0; i < nodes.length; i++) {
            if (!nodes[i].isCompleted && (nodes[i].type == 'lesson' || nodes[i].type == 'checkpoint')) {
              nodes[i] = nodes[i].copyWith(isActive: true);
              updatedUnits[u] = updatedUnits[u].copyWith(nodes: nodes);
              foundActive = true;
              break;
            }
          }
          if (foundActive) break;
        }
      }

      final syncedCurriculum = saved.copyWith(units: updatedUnits);
      state = syncedCurriculum;
      _syncToVocabulary(syncedCurriculum);
      _syncStats(syncedCurriculum);
    } else {
      state = null;
    }
  }

  void _syncStats(CurriculumModel curriculum) {
    final completedIds = <String>{};
    String? activeId;
    for (final unit in curriculum.units) {
      for (final node in unit.nodes) {
        if (node.isCompleted) completedIds.add(node.id);
        if (node.isActive && activeId == null) activeId = node.id;
      }
    }
    activeId ??= _findFirstUncompletedPlayableId(curriculum);
    ref.read(userStatsProvider.notifier).syncState(
          completedIds: completedIds,
          activeId: activeId ?? 'L1',
        );
  }

  void setCurriculum(CurriculumModel curriculum) {
    _stateVersion++;
    state = curriculum;
    _syncToVocabulary(curriculum);
    _syncStats(curriculum);
  }

  String? _findFirstUncompletedPlayableId(CurriculumModel curriculum) {
    for (final unit in curriculum.units) {
      for (final node in unit.nodes) {
        if (!node.isCompleted && (node.type == 'lesson' || node.type == 'checkpoint')) {
          return node.id;
        }
      }
    }
    return null;
  }

  void _syncToVocabulary(CurriculumModel curriculum) {
    ref.read(vocabularyProvider.notifier).syncFromCurriculum(curriculum);
  }

  Future<void> markNodeCompleted(
    String nodeId, {
    int gemsEarned = 20,
    int xpEarned = 15,
  }) async {
    CurriculumModel current = state ??
        CurriculumGeneratorService.getFallbackCurriculum(CurriculumGeneratorService.defaultSurvey);

    List<CurriculumUnit> units = current.units.map((u) => u.copyWith()).toList();
    bool foundCompletedTarget = false;
    String? nextActiveId;

    for (int u = 0; u < units.length; u++) {
      final unit = units[u];
      final nodes = unit.nodes.map((n) => n.copyWith()).toList();

      for (int i = 0; i < nodes.length; i++) {
        if (nodes[i].id == nodeId) {
          nodes[i] = nodes[i].copyWith(isCompleted: true, isActive: false);
          foundCompletedTarget = true;
          continue;
        }

        if (foundCompletedTarget &&
            nextActiveId == null &&
            !nodes[i].isCompleted &&
            (nodes[i].type == 'lesson' || nodes[i].type == 'checkpoint')) {
          nodes[i] = nodes[i].copyWith(isActive: true);
          nextActiveId = nodes[i].id;
        } else if (nodes[i].id != nextActiveId && nodes[i].isActive) {
          if (foundCompletedTarget && nextActiveId != null) {
            nodes[i] = nodes[i].copyWith(isActive: false);
          }
        }
      }

      units[u] = unit.copyWith(nodes: nodes);
    }

    nextActiveId ??= _findFirstUncompletedPlayableId(current.copyWith(units: units));

    if (nextActiveId != null) {
      for (int u = 0; u < units.length; u++) {
        final nodes = units[u].nodes.map((n) {
          if (n.id == nextActiveId) {
            return n.copyWith(isActive: true);
          } else if (n.isActive) {
            return n.copyWith(isActive: false);
          }
          return n;
        }).toList();
        units[u] = units[u].copyWith(nodes: nodes);
      }
    }

    final updated = current.copyWith(units: units);
    _stateVersion++;
    state = updated;

    await CurriculumGeneratorService.saveCurriculumProgress(updated);

    await ref.read(userStatsProvider.notifier).completeLesson(
          nodeId,
          nextLessonId: nextActiveId,
          gemsEarned: gemsEarned,
          xpEarned: xpEarned,
        );
    _syncToVocabulary(updated);
  }

  Future<void> markChestOpened(String chestId, {int gemsEarned = 50, int xpEarned = 30}) async {
    CurriculumModel current = state ??
        CurriculumGeneratorService.getFallbackCurriculum(CurriculumGeneratorService.defaultSurvey);

    final updatedUnits = current.units.map((u) {
      final updatedNodes = u.nodes.map((n) {
        if (n.id == chestId) {
          return n.copyWith(isCompleted: true);
        }
        return n;
      }).toList();
      return u.copyWith(nodes: updatedNodes);
    }).toList();

    final updated = current.copyWith(units: updatedUnits);
    _stateVersion++;
    state = updated;

    await CurriculumGeneratorService.saveCurriculumProgress(updated);

    await ref.read(userStatsProvider.notifier).completeLesson(
          chestId,
          gemsEarned: gemsEarned,
          xpEarned: xpEarned,
        );
  }
}

final curriculumProvider =
    NotifierProvider<CurriculumNotifier, CurriculumModel?>(() {
  return CurriculumNotifier();
});
