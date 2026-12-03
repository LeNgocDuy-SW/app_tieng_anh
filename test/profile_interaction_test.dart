import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:capylingo/core/theme/app_theme.dart';
import 'package:capylingo/providers/user_stats_provider.dart';
import 'package:capylingo/screens/profile/profile_screen.dart';

void main() {
  testWidgets(
    'Profile shows the signed-in learner and cancellation keeps progress',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'auth_is_logged_in': true,
        'auth_current_username': 'minh_learner',
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(userStatsProvider.notifier).reloadForCurrentUser();
      await container.read(userStatsProvider.notifier).completeLesson('L1');
      final before = container.read(userStatsProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: ProfileScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('minh_learner'), findsOneWidget);

      final reset = find.text('Làm lại khảo sát lộ trình');
      await tester.ensureVisible(reset);
      await tester.pump();
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(find.text('Bắt đầu một hành trình mới?'), findsOneWidget);
      expect(
        container.read(userStatsProvider).completedLessonIds,
        contains('L1'),
      );
      await tester.tap(find.text('Giữ hành trình'));
      await tester.pumpAndSettle();
      expect(
        container.read(userStatsProvider).completedLessonIds,
        before.completedLessonIds,
      );
      expect(container.read(userStatsProvider).totalXp, before.totalXp);
      expect(find.byType(ProfileScreen), findsOneWidget);
    },
  );
}
