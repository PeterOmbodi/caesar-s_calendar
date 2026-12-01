import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/infrastructure/debug/debug_tools.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/bloc/settings_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/locale_labels.dart';
import 'package:caesar_puzzle/presentation/pages/settings/solution_indicator_difficulty_x.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_display.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_section_sheet.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_summary_button.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/app_check_status.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/external_links.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/palette_swatches.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/store_links.dart';
import 'package:caesar_puzzle/presentation/services/haptics_support.dart';
import 'package:caesar_puzzle/presentation/theme/game_colors.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_session_difficulty_x.dart';
import 'package:caesar_puzzle/presentation/widgets/controls/app_segmented_control.dart';
import 'package:caesar_puzzle/presentation/widgets/controls/app_switch.dart';
import 'package:caesar_puzzle/presentation/widgets/inset_section.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Settings as an iOS inset grouped list.
class CupertinoSettingsPanel extends StatelessWidget {
  const CupertinoSettingsPanel({super.key});

  @override
  Widget build(final BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    final colors = GameColors.of(context);
    final secondary = colors.textSecondary;
    final background = colors.background;
    return Material(
      color: background,
      child: SafeArea(
        top: false,
        child: BlocBuilder<SettingsCubit, SettingsState>(
          builder: (final context, final state) => CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: Text(S.current.settings),
                automaticallyImplyLeading: false,
                transitionBetweenRoutes: false,
                backgroundColor: background,
                border: null,
              ),
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 24),
                sliver: SliverList.list(
                  children: [
                    const _AccountSection(),
                    _InsetGroup(
                      header: Text(S.current.theme),
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppSegmentedControl<AppTheme>(
                            value: state.theme,
                            segments: {
                              AppTheme.system: S.current.system,
                              AppTheme.light: S.current.light,
                              AppTheme.dark: S.current.dark,
                            },
                            onChanged: cubit.setTheme,
                          ),
                        ),
                      ],
                    ),
                    _InsetGroup(
                      header: Text(S.current.colorScheme),
                      children: const [Padding(padding: EdgeInsets.all(12), child: PaletteSwatches())],
                    ),
                    _InsetGroup(
                      header: Text(S.current.solvability),
                      children: [
                        for (final MapEntry(key: indicator, value: subtitle) in {
                          SolutionIndicator.none: S.current.solutionIndicatorHiddenSubtitle,
                          SolutionIndicator.solvability: S.current.solutionIndicatorSolvabilitySubtitle,
                          SolutionIndicator.countSolutions: S.current.solutionIndicatorCountSubtitle,
                        }.entries)
                          _Row(
                            title: indicator.sessionDifficulty.label,
                            subtitle: subtitle,
                            trailing: _CheckMark(visible: state.solutionIndicator == indicator),
                            onTap: () => cubit.setSolutionIndicator(indicator),
                          ),
                      ],
                    ),
                    ValueListenableBuilder(
                      valueListenable: HapticsSupport.instance.available,
                      builder: (final context, final hapticsAvailable, _) => _InsetGroup(
                        header: Text(S.current.additional),
                        children: [
                          _SwitchRow(
                            title: S.current.timerToggleTitle,
                            subtitle: S.current.timerToggleSubtitle,
                            value: state.showTimer,
                            onChanged: cubit.toggleShowTimer,
                          ),
                          if (hapticsAvailable)
                            _SwitchRow(
                              title: S.current.hapticsTitle,
                              subtitle: S.current.hapticsSubtitle,
                              value: state.haptics,
                              onChanged: cubit.toggleHaptics,
                            ),
                          _SwitchRow(
                            title: S.current.soundsTitle,
                            subtitle: S.current.soundsSubtitle,
                            value: state.sounds,
                            onChanged: cubit.toggleSounds,
                          ),
                        ],
                      ),
                    ),
                    _InsetGroup(
                      header: Text(S.current.general),
                      children: [
                        _SwitchRow(
                          title: S.current.preventOverlapping,
                          subtitle: S.current.preventOverlappingDescription,
                          value: state.preventOverlap,
                          onChanged: cubit.togglePreventOverlap,
                        ),
                        _SwitchRow(
                          title: S.current.snapToGrid,
                          subtitle: S.current.snapToGridDescription,
                          value: state.snapToGridOnTransform,
                          onChanged: cubit.toggleSnapToGrid,
                        ),
                        _SwitchRow(
                          title: S.current.borderConfig,
                          subtitle: S.current.borderConfigDescription,
                          value: state.separateMoveColors,
                          onChanged: cubit.toggleSeparateColors,
                        ),
                      ],
                    ),
                    _InsetGroup(
                      children: [
                        CupertinoListTile.notched(
                          title: Text(languageSectionTitle(Localizations.localeOf(context))),
                          additionalInfo: Text(_languageName(state.localeCode)),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => _pickLanguage(context, state.localeCode),
                        ),
                      ],
                    ),
                    _InsetGroup(
                      children: [
                        if (!kIsWeb)
                          CupertinoListTile(
                            leading: const Icon(CupertinoIcons.globe),
                            title: Text(S.current.accountOpenWebVersion),
                            trailing: const CupertinoListTileChevron(),
                            onTap: () => openWebVersion(context),
                          ),
                        CupertinoListTile(
                          leading: const Icon(CupertinoIcons.lock_shield),
                          title: Text(S.current.privacyPolicy),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () => openPrivacyPolicy(context),
                        ),
                      ],
                    ),
                    if (webStoreLinks() case final links when links.isNotEmpty)
                      _InsetGroup(
                        header: Text(S.current.storeGetApp),
                        children: [
                          for (final link in links)
                            CupertinoListTile(
                              leading: Icon(link.icon),
                              title: Text(link.title),
                              additionalInfo: link.subtitle == null ? null : Text(link.subtitle!),
                              trailing: link.url == null ? null : const CupertinoListTileChevron(),
                              onTap: link.url == null ? null : () => openStoreLink(link),
                            ),
                        ],
                      ),
                    if (kDebugMode)
                      _InsetGroup(
                        header: const Text('Debug'),
                        children: [
                          CupertinoListTile(
                            leading: const Icon(CupertinoIcons.arrow_counterclockwise),
                            title: const Text('Reset help for today'),
                            onTap: () => _resetTodayHelp(context),
                          ),
                          CupertinoListTile(
                            leading: const Icon(CupertinoIcons.checkmark_shield),
                            title: const Text('App Check'),
                            onTap: () => showAppCheckStatus(context),
                          ),
                        ],
                      ),
                    FutureBuilder(
                      future: PackageInfo.fromPlatform(),
                      builder: (final context, final snapshot) => snapshot.hasData
                          ? AppCheckSecretTap(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                                child: Text(
                                  'Version ${snapshot.data!.version}+${snapshot.data!.buildNumber}',
                                  style: TextStyle(fontSize: 13, color: secondary),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _languageName(final String? code) =>
      code == null ? S.current.auto : localeLabels[code]?.native ?? code.toUpperCase();

  Future<void> _pickLanguage(final BuildContext context, final String? current) async {
    final cubit = context.read<SettingsCubit>();
    final picked = await showCupertinoModalPopup<({String? code})>(
      context: context,
      builder: (final popupContext) => _LanguagePicker(current: current),
    );
    if (picked != null) {
      cubit.setLocaleCode(picked.code);
    }
  }
}

class _AccountSection extends StatelessWidget {
  const _AccountSection();

  @override
  Widget build(final BuildContext context) => BlocBuilder<AuthCubit, AuthState>(
    buildWhen: (final p, final n) =>
        p.isAvailable != n.isAvailable ||
        p.user?.uid != n.user?.uid ||
        p.user?.displayName != n.user?.displayName ||
        p.isLoading != n.isLoading,
    builder: (final context, final auth) {
      final user = auth.user;
      final displayName = AccountDisplay.nameOrNickname(user);
      final (:title, :subtitle) = AccountSummaryButton.textFor(auth);
      return _InsetGroup(
        children: [
          CupertinoListTile(
            leadingSize: 40,
            leading: AccountAvatar(
              photoUrl: AccountDisplay.bestPhotoUrl(user),
              fallbackLabel: AccountDisplay.avatarInitial(displayName),
              placeholderIcon: user == null ? CupertinoIcons.person : null,
              radius: 20,
            ),
            title: Text(title),
            subtitle: subtitle.isEmpty ? null : Text(subtitle),
            trailing: const CupertinoListTileChevron(),
            onTap: () => showAccountSectionSheet(context, closeDrawerFirst: true),
          ),
        ],
      );
    },
  );
}

/// An inset grouped section in the game palette instead of the system grouped colours.
class _InsetGroup extends StatelessWidget {
  const _InsetGroup({required this.children, this.header});

  final List<Widget> children;
  final Widget? header;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    return CupertinoListSection.insetGrouped(
      header: header,
      backgroundColor: Colors.transparent,
      separatorColor: colors.gridLine,
      decoration: BoxDecoration(
        color: colors.board,
        borderRadius: const BorderRadius.all(Radius.circular(InsetSection.radius)),
      ),
      children: children,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.subtitle, required this.trailing, this.onTap});

  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(final BuildContext context) => CupertinoListTile(
    padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 14, 10),
    title: Text(title, maxLines: 2),
    subtitle: Text(subtitle, maxLines: 3),
    trailing: trailing,
    onTap: onTap,
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(final BuildContext context) => _Row(
    title: title,
    subtitle: subtitle,
    trailing: AppSwitch(value: value, onChanged: onChanged, semanticLabel: title),
  );
}

/// Keeps its width when hidden, so the text beside it does not reflow.
class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.visible});

  final bool visible;

  @override
  Widget build(final BuildContext context) => Visibility.maintain(
    visible: visible,
    child: Icon(CupertinoIcons.check_mark, size: 20, color: GameColors.of(context).active),
  );
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker({required this.current});

  final String? current;

  @override
  Widget build(final BuildContext context) {
    final codes = [null, ...S.delegate.supportedLocales.map((final l) => l.languageCode)];
    final showEnglish = Localizations.localeOf(context).languageCode != 'en';
    return Container(
      height: MediaQuery.sizeOf(context).height * 0.7,
      decoration: BoxDecoration(
        color: GameColors.of(context).background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
      ),
      child: SafeArea(
        top: false,
        child: ListView(
          children: [
            _InsetGroup(
              children: [
                for (final code in codes)
                  CupertinoListTile(
                    title: Text(code == null ? S.current.auto : localeLabels[code]?.native ?? code.toUpperCase()),
                    subtitle: showEnglish && code != null && localeLabels[code] != null
                        ? Text(localeLabels[code]!.english)
                        : null,
                    trailing: _CheckMark(visible: code == current),
                    onTap: () => Navigator.of(context).pop((code: code)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _resetTodayHelp(final BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  await DebugTools.resetTodayHelp();
  messenger?.showSnackBar(const SnackBar(content: Text('Help for today reset')));
}
