import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/layout/screen_spec.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/actions/game_action.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/chrome/glass_chrome.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/start_card.dart';
import 'package:caesar_puzzle/presentation/pages/settings/bloc/settings_cubit.dart';
import 'package:caesar_puzzle/presentation/theme/app_palette.dart';
import 'package:caesar_puzzle/presentation/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (size, padding) in const [
    (Size(466, 678), FakeViewPadding(right: 84, bottom: 34)),
    (Size(678, 466), FakeViewPadding(left: 84, bottom: 34)),
    (Size(669, 951), FakeViewPadding(top: 82, bottom: 34)),
    (Size(951, 669), FakeViewPadding(right: 84, bottom: 34)),
    (Size(320, 568), FakeViewPadding(top: 20)),
    (Size(440, 956), FakeViewPadding(top: 62, bottom: 34)),
    (Size(820, 1180), FakeViewPadding(top: 24, bottom: 20)),
  ]) {
    testWidgets('five actions fit and More works inside the safe area at $size', (final tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = padding;
      addTearDown(tester.view.reset);
      GameActionId? invoked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeData.of(AppPalette.classic, Brightness.light).copyWith(platform: TargetPlatform.iOS),
          localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.delegate.supportedLocales,
          home: Scaffold(
            body: SafeArea(
              child: Builder(
                builder: (final context) => GlassChrome(
                  spec: ScreenSpec.of(context),
                  actions: const [
                    GameAction(GameActionId.history, slot: ActionSlot.primary),
                    GameAction(GameActionId.hint, slot: ActionSlot.primary),
                    GameAction(GameActionId.undo, slot: ActionSlot.primary),
                    GameAction(GameActionId.redo, slot: ActionSlot.primary),
                    GameAction(GameActionId.layouts, slot: ActionSlot.overflow),
                  ],
                  onInvoke: (final action, _) => invoked = action.id,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final choice = showStartCard(
        tester.element(find.byType(GlassChrome)),
        dateCells: () => const [Rect.fromLTWH(154, 132, 38, 38), Rect.fromLTWH(96, 246, 38, 38)],
        boardChanges: const Stream.empty(),
        initial: SolutionIndicator.solvability,
      );
      await tester.pumpAndSettle();
      expect(find.text(S.current.onboardingGoalTitle), findsOneWidget);
      await tester.tap(find.text(S.current.startPlay));
      await tester.pumpAndSettle();
      expect(find.text(S.current.startPlay), findsNothing);
      expect(await choice, SolutionIndicator.solvability);
      final targets = find.byType(InkWell);
      expect(targets, findsNWidgets(5));
      final rail = size.height < 480 && size.width > size.height;
      var end = 0.0;
      for (final target in targets.evaluate()) {
        final rect = tester.getRect(find.byWidget(target.widget));
        expect(rail ? rect.top : rect.left, greaterThanOrEqualTo(end - 1e-9));
        expect(rect.width, greaterThanOrEqualTo(44));
        expect(rect.height, greaterThanOrEqualTo(44));
        expect(rect.right, lessThanOrEqualTo(size.width - padding.right));
        expect(rect.left, greaterThanOrEqualTo(padding.left));
        expect(rect.bottom, lessThanOrEqualTo(size.height - padding.bottom));
        expect(rect.top, greaterThanOrEqualTo(padding.top));
        end = rail ? rect.bottom : rect.right;
      }
      await tester.tap(find.text(S.current.toolbarMore));
      await tester.pumpAndSettle();
      final layouts = find.text(S.current.headerLayoutsTooltip);
      expect(tester.getRect(layouts).right, lessThanOrEqualTo(size.width - padding.right));
      await tester.tap(layouts);
      await tester.pumpAndSettle();
      expect(invoked, GameActionId.layouts);
    });
  }
}
