import 'package:dilse/core/theme/app_theme.dart';
import 'package:dilse/core/theme/tokens/app_sizes.dart';
import 'package:dilse/core/widgets/dilse_logo.dart';
import 'package:dilse/features/auth/viewmodels/auth_viewmodel.dart';
import 'package:dilse/features/home/views/daily_launch_intro_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DailyLaunchIntroOverlay & AuthViewModel', () {
    test(
      'AuthViewModel defaults shouldPlayDailyLaunchIntro to false cleanly',
      () {
        final authVm = AuthViewModel();
        addTearDown(authVm.dispose);

        expect(authVm.shouldPlayDailyLaunchIntro, isFalse);
        authVm.consumeDailyLaunchIntro();
        expect(authVm.shouldPlayDailyLaunchIntro, isFalse);
      },
    );

    testWidgets(
      'animates centered logo without "ilSe" name, shrinks & glides to target rect in 1.5s across Dark & Light themes',
      (tester) async {
        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          final targetKey = GlobalKey();
          bool handedOff = false;
          bool completed = false;
          bool showOverlay = true;

          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(theme.brightness),
              theme: theme,
              home: StatefulBuilder(
                builder: (context, setState) {
                  return Scaffold(
                    body: Stack(
                      children: [
                        Positioned(
                          left: 16,
                          top: 40,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Opacity(
                                opacity: handedOff ? 1.0 : 0.0,
                                child: DilSeLogo(
                                  key: targetKey,
                                  size: AppSizes.standard.iconMd,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text('Home'),
                            ],
                          ),
                        ),
                        if (showOverlay)
                          DailyLaunchIntroOverlay(
                            targetLogoKey: targetKey,
                            onTargetHandoff: () {
                              setState(() => handedOff = true);
                            },
                            onComplete: () {
                              setState(() {
                                completed = true;
                                showOverlay = false;
                              });
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );

          // First frame lays out target and starts the 1500ms animation.
          await tester.pump();
          expect(find.text('ilSe'), findsNothing);
          expect(find.byType(DailyLaunchIntroOverlay), findsOneWidget);

          // At 150ms (Phase 1 center trace), logo is near screen center (width ~ 64).
          await tester.pump(const Duration(milliseconds: 150));
          expect(handedOff, isFalse);
          expect(completed, isFalse);

          // Mid-glide (~1100ms): overlay logo should be visibly smaller than 64 and near top-left.
          await tester.pump(const Duration(milliseconds: 950));
          final overlayLogo = tester.getRect(
            find.descendant(
              of: find.byType(DailyLaunchIntroOverlay),
              matching: find.byType(DilSeLogo),
            ),
          );
          expect(overlayLogo.width, lessThan(AppSizes.standard.avatarLg));
          expect(overlayLogo.width, greaterThan(AppSizes.standard.iconMd));
          expect(overlayLogo.top, lessThan(220));

          // Finish past 1500ms: handed off and removed cleanly.
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(handedOff, isTrue);
          expect(completed, isTrue);
          expect(find.byType(DailyLaunchIntroOverlay), findsNothing);
        }
      },
    );

    testWidgets('skips animation immediately when disableAnimations is true', (
      tester,
    ) async {
      final targetKey = GlobalKey();
      bool handedOff = false;
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    left: 16,
                    top: 40,
                    child: DilSeLogo(
                      key: targetKey,
                      size: AppSizes.standard.iconMd,
                    ),
                  ),
                  DailyLaunchIntroOverlay(
                    targetLogoKey: targetKey,
                    onTargetHandoff: () => handedOff = true,
                    onComplete: () => completed = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(handedOff, isTrue);
      expect(completed, isTrue);
    });
  });
}
