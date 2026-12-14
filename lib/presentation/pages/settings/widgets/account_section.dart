import 'package:caesar_puzzle/application/leaderboard/nickname_generator.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_status.dart';
import 'package:caesar_puzzle/presentation/auth/auth_failure_message.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/achievements/achievements_screen.dart';
import 'package:caesar_puzzle/presentation/pages/leaderboard/leaderboard_screen.dart';
import 'package:caesar_puzzle/presentation/pages/settings/bloc/public_profile_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_display.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/delete_account_dialog.dart';
import 'package:caesar_puzzle/presentation/theme/game_colors.dart';
import 'package:caesar_puzzle/presentation/widgets/confirm_dialog.dart';
import 'package:caesar_puzzle/presentation/widgets/controls/app_switch.dart';
import 'package:caesar_puzzle/presentation/widgets/inset_section.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

const _sectionGap = SizedBox(height: 28);

class AccountSection extends StatefulWidget {
  const AccountSection({required this.auth, super.key});

  final AuthState auth;

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  @override
  void didUpdateWidget(covariant final AccountSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.auth.pendingCloudReplace;
    final current = widget.auth.pendingCloudReplace;
    if (current != null && previous != current) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showCloudReplaceDialog();
      });
    }
  }

  Future<void> _showCloudReplaceDialog() async {
    final cubit = context.read<AuthCubit>();
    final shouldContinue = await ConfirmDialog.show(
      context,
      title: S.current.accountCloudReplaceTitle,
      message: S.current.accountCloudReplaceMessage,
      cancelLabel: S.current.accountCloudReplaceCancel,
      confirmLabel: S.current.accountCloudReplaceContinue,
      isDefault: true,
    );
    if (!mounted) return;
    if (shouldContinue) {
      await cubit.confirmCloudReplace();
      return;
    }
    await cubit.cancelCloudReplace();
  }

  Future<void> _setLeaderboardVisibility(final bool enabled) async {
    final cubit = context.read<PublicProfileCubit>();
    if (!enabled) {
      final confirmed = await ConfirmDialog.show(
        context,
        title: S.current.accountLeaderboardHideTitle,
        message: S.current.accountLeaderboardHideMessage,
        cancelLabel: S.current.historySessionDialogCancel,
        confirmLabel: S.current.accountLeaderboardHideConfirm,
        destructive: true,
      );
      if (!mounted || !confirmed) return;
    }
    cubit.toggleEnabled(enabled);
  }

  Future<void> _showDeleteAccountDialog() async {
    final cubit = context.read<AuthCubit>();
    final provider = _providerLabel(widget.auth.user);
    if (provider == 'Apple' && !_canRevokeAppleAccess) {
      await DeleteAccountDialog.showAppleUnsupported(context);
      return;
    }
    final deleteLocalHistory = await DeleteAccountDialog.show(
      context,
      message: [
        S.current.accountDeleteMessage,
        if (provider != null) S.current.accountDeleteConfirmIdentityMessage(provider),
      ].join('\n\n'),
      confirmLabel: provider == null
          ? S.current.accountDeleteAction
          : S.current.accountDeleteContinueToProvider(provider),
    );
    if (!mounted || deleteLocalHistory == null) return;
    await cubit.deleteAccount(deleteLocalHistory: deleteLocalHistory);
  }

  @override
  Widget build(final BuildContext context) {
    final auth = widget.auth;
    final colors = GameColors.of(context);
    if (!auth.isAvailable) {
      return _Note(S.current.accountFirebaseUnavailable, color: colors.textSecondary);
    }
    final publicProfile = context.watch<PublicProfileCubit>().state;
    final syncError = publicProfile.syncStatus.lastError;
    final errors = [
      auth.failure?.localizedMessage(S.current),
      publicProfile.errorMessage,
      if (syncError != null) S.current.accountSyncLastError(syncError),
    ].nonNulls;
    final user = auth.user;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (user == null)
          _SignedOut(auth: auth)
        else
          _SignedIn(
            auth: auth,
            user: user,
            publicProfile: publicProfile,
            onSetVisibility: _setLeaderboardVisibility,
            onDeleteAccount: _showDeleteAccountDialog,
          ),
        for (final error in errors)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _Note(error, color: colors.bad),
          ),
      ],
    );
  }
}

/// As in the deletion flow: Apple access can be revoked only in the Apple apps.
bool get _canRevokeAppleAccess =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

/// Apple first, as in the deletion flow: its token must be revoked.
String? _providerLabel(final User? user) {
  final providerIds = {for (final profile in user?.providerData ?? const <UserInfo>[]) profile.providerId};
  if (providerIds.contains('apple.com')) return 'Apple';
  if (providerIds.contains('google.com')) return 'Google';
  return null;
}

class _Note extends StatelessWidget {
  const _Note(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(final BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 15, height: 20 / 15, color: color),
    ),
  );
}

class _SignedOut extends StatelessWidget {
  const _SignedOut({required this.auth});

  final AuthState auth;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    final cubit = context.read<AuthCubit>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final platform = Theme.of(context).platform;
    final supportsAppleSignIn = kIsWeb || platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Note(
          supportsAppleSignIn ? S.current.accountAndSyncDescription : S.current.accountAndSyncDescriptionGoogle,
          color: colors.textSecondary,
        ),
        const SizedBox(height: 16),
        if (supportsAppleSignIn) ...[
          // Apple's button style: black on light, white on dark.
          _SignInButton(
            label: S.current.accountContinueWithApple,
            icon: Icons.apple,
            background: isDark ? Colors.white : Colors.black,
            foreground: isDark ? Colors.black : Colors.white,
            onPressed: auth.isLoading ? null : cubit.signInWithApple,
          ),
          const SizedBox(height: 10),
        ],
        _SignInButton(
          label: S.current.accountContinueWithGoogle,
          background: colors.board,
          foreground: colors.text,
          border: colors.boardBorder,
          onPressed: auth.isLoading ? null : cubit.signInWithGoogle,
        ),
        if (auth.isLoading)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
      ],
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn({
    required this.auth,
    required this.user,
    required this.publicProfile,
    required this.onSetVisibility,
    required this.onDeleteAccount,
  });

  final AuthState auth;
  final User user;
  final PublicProfileState publicProfile;
  final ValueChanged<bool> onSetVisibility;
  final VoidCallback onDeleteAccount;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    final cubit = context.read<AuthCubit>();
    final profileCubit = context.read<PublicProfileCubit>();
    final realName = AccountDisplay.bestDisplayName(user);
    final displayName = AccountDisplay.nameOrNickname(user);
    final provider = _providerLabel(user);
    git add lib/presentation/auth/bloc/auth_cubit.dart lib/presentation/pages/settings/widgets/account_section.dart test/presentation/auth/bloc/auth_cubit_test.dart && \
    git commit -m "fix(account): keep the profile locked until deletion finishes"    final busy = auth.isLoading;
    void open(final Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsetSection(
          children: [
            InsetRow(
              leading: AccountAvatar(
                photoUrl: AccountDisplay.bestPhotoUrl(user),
                fallbackLabel: AccountDisplay.avatarInitial(displayName),
                radius: 18,
              ),
              title: displayName ?? S.current.accountSignedInFallback,
              subtitle: provider == null ? null : S.current.accountSignedInWith(provider),
            ),
            InsetRow(
              icon: Icons.emoji_events_outlined,
              title: S.current.achievementsTitle,
              trailing: Icon(Icons.chevron_right, color: colors.textSecondary),
              onTap: busy ? null : () => open(const AchievementsScreen()),
            ),
          ],
        ),
        _sectionGap,
        InsetSection(
          footer: S.current.accountLeaderboardFooter,
          children: [
            InsetRow(
              icon: Icons.visibility_outlined,
              title: S.current.accountLeaderboardVisibility,
              subtitle: S.current.accountLeaderboardNickname(
                NicknameGenerator.nickname(uid: user.uid, displayName: publicProfile.showName ? realName : null),
              ),
              trailing: AppSwitch(
                value: publicProfile.enabled,
                onChanged: publicProfile.isLoading || busy ? null : onSetVisibility,
                semanticLabel: S.current.accountLeaderboardVisibility,
              ),
            ),
            if (publicProfile.enabled)
              InsetRow(
                icon: Icons.badge_outlined,
                title: S.current.accountLeaderboardShowName,
                trailing: AppSwitch(
                  value: publicProfile.showName,
                  onChanged: busy ? null : profileCubit.toggleShowName,
                  semanticLabel: S.current.accountLeaderboardShowName,
                ),
              ),
            InsetRow(
              icon: Icons.leaderboard_outlined,
              title: S.current.leaderboardTitle,
              trailing: Icon(Icons.chevron_right, color: colors.textSecondary),
              onTap: busy ? null : () => open(const LeaderboardScreen()),
            ),
          ],
        ),
        _sectionGap,
        InsetSection(
          children: [_SyncRow(sync: publicProfile.syncStatus, isAuthLoading: busy)],
        ),
        _sectionGap,
        InsetSection(
          children: [
            InsetRow(
              icon: Icons.logout,
              title: S.current.accountSignOut,
              onTap: busy ? null : cubit.signOut,
            ),
            InsetRow(
              icon: Icons.delete_outline,
              title: S.current.accountDeleteAction,
              titleColor: colors.bad,
              onTap: busy ? null : onDeleteAccount,
            ),
          ],
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
      ],
    );
  }
}

class _SyncRow extends StatelessWidget {
  const _SyncRow({required this.sync, required this.isAuthLoading});

  final SyncStatus sync;
  final bool isAuthLoading;

  @override
  Widget build(final BuildContext context) => InsetRow(
    icon: Icons.sync,
    title: S.current.accountSyncNow,
    subtitle: sync.isSyncing ? S.current.accountSyncInProgress : _syncedLabel(context),
    trailing: sync.isSyncing
        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
        : null,
    onTap: sync.isSyncing || isAuthLoading ? null : context.read<PublicProfileCubit>().requestSyncNow,
  );

  String _syncedLabel(final BuildContext context) {
    final ms = sync.lastSuccessAtMs;
    if (ms == null) {
      return S.current.accountNotSyncedYet;
    }
    final at = DateTime.fromMillisecondsSinceEpoch(ms);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final isToday = DateUtils.isSameDay(at, DateTime.now());
    return S.current.accountSyncedAt(isToday ? time : '${DateFormat.MMMd().format(at)}, $time');
  }
}

class _SignInButton extends StatelessWidget {
  const _SignInButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.icon,
    this.border,
  });

  final String label;
  final IconData? icon;
  final Color background;
  final Color foreground;
  final Color? border;
  final VoidCallback? onPressed;

  @override
  Widget build(final BuildContext context) => SizedBox(
    height: 50,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background.withValues(alpha: 0.5),
        disabledForegroundColor: foreground.withValues(alpha: 0.6),
        side: border == null ? null : BorderSide(color: border!),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 22), const SizedBox(width: 8)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    ),
  );
}
