import 'package:bloc/bloc.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/auth/account_notices.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late _Cubit cubit;

  setUp(() => cubit = _Cubit());
  tearDown(() => cubit.close());

  Future<void> pumpApp(final WidgetTester tester, {final TargetPlatform platform = TargetPlatform.android}) async {
    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: cubit,
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.delegate.supportedLocales,
          home: const AccountNotices(child: Scaffold(body: SizedBox.expand())),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(final WidgetTester tester, final String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('account deleted on another device', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets('asks once and keeps the history on ${platform.name}', (final tester) async {
        await pumpApp(tester, platform: platform);

        cubit.push(cubit.state.copyWith(deletedAccountUid: 'u1'));
        await tester.pumpAndSettle();
        cubit.push(cubit.state.copyWith(isLoading: true));
        await tester.pumpAndSettle();

        expect(find.text(S.current.accountDeletedTitle), findsOneWidget);
        expect(find.byType(CupertinoAlertDialog), platform == TargetPlatform.iOS ? findsOneWidget : findsNothing);
        expect(find.byType(Dialog), platform == TargetPlatform.iOS ? findsNothing : findsOneWidget);
        await tapText(tester, S.current.accountDeletedKeep);

        expect(cubit.calls, ['keep']);
        expect(find.text(S.current.accountDeletedTitle), findsNothing);
      });
    }

    testWidgets('deleting the local history is an explicit choice', (final tester) async {
      await pumpApp(tester);
      cubit.push(cubit.state.copyWith(deletedAccountUid: 'u1'));
      await tester.pumpAndSettle();

      await tapText(tester, S.current.accountDeletedDeleteLocal);

      expect(cubit.calls, ['delete']);
    });

    testWidgets('dismissing postpones the question without deleting anything', (final tester) async {
      await pumpApp(tester);
      cubit.push(cubit.state.copyWith(deletedAccountUid: 'u1'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(cubit.calls, ['postpone']);
    });

    testWidgets('closes without a decision once settled in another tab or by another sign-in', (final tester) async {
      await pumpApp(tester);
      cubit.push(cubit.state.copyWith(deletedAccountUid: 'u1'));
      await tester.pumpAndSettle();

      cubit.push(cubit.state.copyWith(deletedAccountUid: null));
      await tester.pumpAndSettle();

      expect(find.text(S.current.accountDeletedTitle), findsNothing);
      expect(cubit.calls, isEmpty);
    });
  });

  group('history kept from a deleted account at sign-in', () {
    for (final (label, call) in [
      (() => S.current.accountRetainedHistoryUpload, 'upload'),
      (() => S.current.accountRetainedHistoryDelete, 'discard'),
      (() => S.current.accountRetainedHistoryCancel, 'cancel'),
    ]) {
      testWidgets('$call', (final tester) async {
        await pumpApp(tester);
        cubit.push(cubit.state.copyWith(pendingRetainedHistory: const RetainedHistoryRequest(uid: 'u2')));
        await tester.pumpAndSettle();

        await tapText(tester, label());

        expect(cubit.calls, [call]);
      });
    }

    testWidgets('cannot be dismissed by tapping outside', (final tester) async {
      await pumpApp(tester);
      cubit.push(cubit.state.copyWith(pendingRetainedHistory: const RetainedHistoryRequest(uid: 'u2')));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.text(S.current.accountRetainedHistoryTitle), findsOneWidget);
      expect(cubit.calls, isEmpty);
    });
  });

  testWidgets('an ended session offers to sign in again without claiming a deletion', (final tester) async {
    await pumpApp(tester);
    cubit.push(cubit.state.copyWith(endedSessionUid: 'u1'));
    await tester.pumpAndSettle();

    expect(find.text(S.current.accountSessionEndedMessage), findsOneWidget);
    expect(find.text(S.current.accountDeletedTitle), findsNothing);
    await tapText(tester, S.current.accountSessionEndedLater);

    expect(cubit.calls, ['dismissEnded']);
  });
}

class _Cubit extends Cubit<AuthState> implements AuthCubit {
  _Cubit() : super(const AuthState(isAvailable: true, isLoading: false));

  final calls = <String>[];

  void push(final AuthState next) => emit(next);

  @override
  Future<void> keepDeletedAccountHistory() async {
    calls.add('keep');
    emit(state.copyWith(deletedAccountUid: null));
  }

  @override
  Future<void> deleteDeletedAccountHistory() async {
    calls.add('delete');
    emit(state.copyWith(deletedAccountUid: null));
  }

  @override
  void postponeDeletedAccountDecision() {
    calls.add('postpone');
    emit(state.copyWith(deletedAccountUid: null));
  }

  @override
  void dismissEndedSession() {
    calls.add('dismissEnded');
    emit(state.copyWith(endedSessionUid: null));
  }

  @override
  Future<void> uploadRetainedHistory() async {
    calls.add('upload');
    emit(state.copyWith(pendingRetainedHistory: null));
  }

  @override
  Future<void> discardRetainedHistory() async {
    calls.add('discard');
    emit(state.copyWith(pendingRetainedHistory: null));
  }

  @override
  Future<void> cancelRetainedHistory() async {
    calls.add('cancel');
    emit(state.copyWith(pendingRetainedHistory: null));
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}
