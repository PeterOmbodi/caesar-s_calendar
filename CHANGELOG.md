## 1.14.12+60
- all five game controls fit on the outer screen of iPhone Duo, including More
- the puzzle date stays visible when folding iPhone Duo in landscape
- race headers and results fit narrow screens
- the History calendar shows the last weeks of the month on compact screens

## 1.14.11+59
- deleting the account keeps the game history on this device unless you check the option to delete it too
- when the account is deleted on another device, sync stops and you choose whether to keep the history here
- game history kept from a deleted account is uploaded to another account only if you agree when signing in
- other devices can no longer upload data again under a deleted account
- on the web, an account created with Apple explains that it can be deleted in the iOS app

## 1.14.10+58
- tablets: controls stay in the same place across modes and orientations
- tablets in landscape: race result in place of the tray
- board layouts: close button; tapping the current layout closes the dialog

## 1.14.9+57
- the race button is hidden while you edit the board layout

## 1.14.8+56
- new players see a note on the race button after the first-run card: race a friend or a bot, no account needed
- the race button has a caption
- a room link opens its lobby even if it comes while the first-run card is open
- a lobby opened by a room link highlights Join the game
- an error from creating a game or racing a bot shows under that button, not under the room code
- a room link opened while waiting in another room takes you to the new room; if an opponent is already there, you are asked first; during a race the code waits in the lobby
- fix an endless spinner when moving to another room by a link
- remove the hidden App Check status from the version line in Settings

## 1.14.7+55
- iOS: fixed the privacy declarations of the bundled libraries for App Store review
- iOS: the game history uses the system SQLite

## 1.14.6+54
- keep the name shared on the first Apple sign-in; without a name, the account shows its ranking nickname instead of a question mark
- a race goes on when the opponent drops out or gives up
- coming back to a race no longer changes its result
- laurels only in the race result; a checkered flag for finishers in the standings
- Privacy Policy and Open web version links in Settings, also without an account; a link that cannot be opened shows a message

## 1.14.5+53
- fix Google sign-in on Android release builds

## 1.14.4+52
- built with Flutter 3.50
- dialogs are built on the app's own adaptive components instead of a discontinued third-party package
- pick a colour scheme in Settings: Classic, Purple, Bronze, Laurel or Terracotta, or System colours on Android 12 and later; the board, buttons and history map follow it
- one look for buttons, fields, switches, selectors and menus on every screen outside the game, on Android and iOS
- warm cards and sheets in the colours of the game board instead of the system grey
- Settings are grouped into cards on Android, like on iOS
- statistics filters sit under one Period heading

## 1.14.3+51
- the same account cannot be in a room from two devices at once; a second device is told to close the room on the first one
- two players with the same profile colour get different colours in a race
- the race lobby emblem scrolls away, so the room code field stays reachable with the keyboard open on a phone in landscape
- the race standings show nicknames where there is room: above the menu on a tablet or the web, and as short codes (FM77, PET) in a wider side column on a phone in landscape, where the race buttons are icons in two columns
- on a phone in landscape the race result takes the place of the tray, below the header, and its board fits the screen
- the winner's avatar wears a laurel wreath in the standings and in the result
- one layout rule for the game and the race screens: in small windows the header no longer covers the board, and the race standings stand beside the board or the tray without covering them
- after a race the Leave button is gone: the cross in the header leaves; the host keeps Race again
- the race against the solver is now called Race a bot

## 1.14.2+50
- in a race the first to solve sees the win at once, with a short vibration; the others get 15 seconds to finish instead of 60
- while the others still race, the result shows their progress and the seconds left; the header names the first finisher and the race clock counts down
- the fastest finisher has a laurel in the standings

## 1.14.1+49
- a piece dropped where it does not fit lands on the last free spot it passed, instead of going back
- a piece taken from the board and dropped outside the board and the tray goes to the tray
- with Snap to Grid on, a piece turned or flipped on the board moves to the nearest free cells instead of covering other pieces
- cancel a drawing by tapping outside it, on a block, a date cell or a piece; Undo clears the drawing first
- drawing no longer goes over the cells of today's date
- fix a drawing staying on the board after redo, a hint, a turn or a flip
- fix the move sound missing on Android, mostly on the first move

## 1.14.0+48
- add Race: a duel with a friend on a random date, joined by a room code, a link or a QR code; five start lights, live standings and a result with the final boards of all players
- race the solver on your device without an account or network, at three levels: Recruit, Legionary and Centurion; solving first ends the race at once
- the race button in the header shows a Roman head; board layouts moved to the More menu
- the race lobby has a laurel emblem, and the winner of a race gets a laurel wreath
- races do not count for records, streaks or achievements
- a Race section in How to play
- race texts in all 26 languages
- month names on the board fit their cells in every language; Bulgarian and Lithuanian show month names instead of numbers, Estonian short names instead of full ones

## 1.13.1+47
- hints and showing solutions no longer change your level: a game with help stays on its level but does not count for records
- the help mark covers the whole puzzle of the day, also after Restart and on your other devices; games solved before it still count
- before the first help on a puzzle that counts for records, a warning explains what it changes; Hard no longer shows the number of solutions first
- History marks sessions that count for records with a flame
- My achievements: Solved on Hard, fastest solve, best streak and solved without help count only games without help; calendar dates are coloured by level
- History statistics: Solved (hard), Hard rate and best streak count only games without help
- rules for records and achievements: an info button on both screens and new sections in How to play
- leaderboard rows are read as one label by VoiceOver and TalkBack
- no ripple on buttons on iOS
- fix redo after rotating or flipping a piece following an undo
- fix sync skipping documents after working offline; sync now retries by itself after a failure

## 1.13.0+46
- add leaderboards for the daily puzzle on the Medium and Hard levels: time today, points for the week, month and year, and streaks
- taking part is optional and turned on in the account; the nickname is anonymous unless you choose to show your name
- points depend on the difficulty of the day; only the daily puzzle solved on its own date on the Standard layout counts
- on Medium, hints and showing solutions first warn that the game will count as Easy
- streaks in History and My achievements count only puzzles solved on their own date, and History shows when a session was solved
- account sheet, sections and rows use Material on Android
- fix sync missing sessions uploaded late by another device
- deleting the account also deletes cloud data and leaderboard entries

## 1.12.2+45
- use the app's own move sound instead of the system click: it now plays on the web and no longer depends on Android system sound settings

## 1.12.1+44
- use Liquid Glass switches and segmented controls on iOS
- in iOS settings, only the switch toggles an option, as in the system Settings app

## 1.12.0+43
- use Material 3 controls, dialogs, settings, and page transitions on Android, with predictive back
- use native page transitions and back gestures on iOS for History and My Achievements
- pick the History date on a grid shaped like the current board layout
- give the board the full height in phone landscape, with the header above the tray
- fix pieces jumping in the tray when rotating the device
- draw edge-to-edge system bars on Android and match the splash screen to the game colors
- web: match the device look in mobile browsers and use a desktop Material look elsewhere
- web: limit the game and History width on wide windows
- web: rotate pieces with the mouse wheel and flip them with a right click
- web: download the achievements image when the browser cannot share files
- web: add a loading indicator, page metadata, and app store links in settings

## 1.11.0+42
- refresh the visual style and adaptive layouts for phones, tablets, and desktop
- add My Achievements with calendar progress, personal milestones, and image sharing
- add saved board layouts and a dedicated editor, replacing the board unlock settings
- update piece controls: select a piece first, then rotate or flip it using gestures or the toolbar
- replace the onboarding tour with a start card and contextual first-use tips
- add an animated how-to-play guide, localized across all supported languages
- add optional move sounds and basic VoiceOver support for the game screen

## 1.10.1+40
- add wide-layout side-by-side view for sessions and statistics

## 1.10.0+39
- add Statistics tab to the History screen with week, month, and year filters
- show solve rate, hard-mode rate, best streak, hints used, time played, and average moves per solve
- add current year / all years scope toggle for statistics

## 1.9.4+38
- fix saved session restoration after adaptive layout changes on wide screens
- fix Firebase initialization for web builds running in iOS browsers

## 1.9.3+37
- improve adaptive puzzle layout on tablets, web, and desktop
- add toggleable settings panel behavior on wide screens
- scale grid labels, timer display, and account avatar from the puzzle cell size
- support three-digit timer minutes and overflow display

## 1.9.2+36
- add difficulty selection to onboarding
- animate onboarding progress
- allow extending a drawn group by tapping an adjacent free cell
- improve initial piece centering across screen orientations
- fix iOS project configuration
- improve cloud sync and public profile stability
- simplify account UI and hide the internal user ID

## 1.9.1+35
- add draw piece tutorial step

## 1.9.0+34
- add drawn piece placement on the calendar grid
- color drawn groups by commit status: too small, valid, or invalid
- preserve undo/redo, transform state, and user-move tracking for drawn placements

## 1.8.4+33
- small onboarding improvements

## 1.8.3+32
- add one-time info dialogs for bottom toolbar actions
- add Account & Sync info dialog and web-version link in account settings
- add localized strings for the new onboarding and account resources across all supported locales

## 1.8.2+31
- add medium difficulty for solvability indicator sessions
- save and restore session difficulty
- map session difficulty to the selected solvability indicator mode
- rearrange Settings screen sections

## 1.8.1+30
- move puzzle actions into floating bottom toolbars
- add collapsible main controls and More controls panels
- show solution navigation in place of undo/redo while previewing solutions
- add account control and rework solvability indicators in board service cells

## 1.8.0+29
- interactive onboarding flow for first launch
- onboarding replay support
- version-aware onboarding replay prompts

## 1.7.0+28
- extract generic `exact_cover_dlx` package under `packages/exact_cover_dlx`
- switch app DI to the new package-based solver while keeping the legacy in-app DLX implementation as fallback code

## 1.6.0+27
- add Google sign-in and Apple sign-in
- add cross-device puzzle session sync for signed-in users 
- add Firebase App Check support with web debug flow for localhost
- add account and sync management section in Settings:
  - public profile toggle
  - sync status
  - manual sync action
  - sign-out and delete-account actions

## 1.5.0+26
- add manual locale selection in settings panel
- disable hint for solved puzzle
- ios, fix distribution settings
 
## 1.4.13+25
- adjust how-to-play dialog spacing on iOS

## 1.4.12+24
- fix(android): Remove deprecated display cutout flag from Android launch themes
- refactor(history): HistoryScreen UI composition and reduce initial render overhead

## 1.4.11+23
- add History page transition
- fix solvability mark size
- use applicableSolutions to determine solved status

## 1.4.10+22
- add 24 new locale bundles
  bg — Bulgarian (български)
  cs — Czech (čeština)
  da — Danish (dansk)
  de — German (Deutsch)
  es — Spanish (español)
  et — Estonian (eesti)
  fi — Finnish (suomi)
  fr — French (français)
  hr — Croatian (hrvatski)
  hu — Hungarian (magyar)
  is — Icelandic (íslenska)
  it — Italian (italiano)
  lt — Lithuanian (lietuvių)
  lv — Latvian (latviešu)
  mk — Macedonian (македонски)
  nb — Norwegian Bokmål (norsk bokmål)
  nl — Dutch (Nederlands)
  pl — Polish (polski)
  pt — Portuguese (português)
  ro — Romanian (română)
  sk — Slovak (slovenčina)
  sl — Slovenian (slovenščina)
  sq — Albanian (shqip)
  sv — Swedish (svenska)

## 1.4.9+21
- detect custom config by actual layout
- highlight custom sessions

## 1.4.8+20
- mass upgrade dependencies
- migrate drift to 2.32/sqlite3 v3, refresh web wasm assets

## 1.4.7+19
- expand "How to Play" content:
  - add guidance for drag shadow meaning (green/red)
  - add indicator explanations for possible solutions counter, timer, and solution index
  - enhance examples with `FlipFlapDisplay`-based visuals
- add new localization keys for the updated "How to Play" section in `en` and `uk`
- fix first info-cell flip label refresh on theme switch by including theme brightness in the widget key

## 1.4.6+18
- add invalid move feedback for config-piece transforms:
  - invalid `flip`/`rotate` is shown briefly, then rolled back automatically
  - selection is cleared after rollback
- improve config transform safety by blocking overlaps between `isConfigItem` pieces
- fix drag/drop timer behavior: preserve existing `firstMoveAt` on piece drop
- rework puzzle overlay layering to keep drag stable and avoid gesture loss while preserving info overlays
- add regression tests for:
  - invalid transform feedback + rollback
  - preserving `firstMoveAt` after drag/drop
  - config-piece transform overlap scenarios

## 1.4.5+17
- prevent overlap between `isConfigItem` pieces during `flip`/`rotate` by adding a cell-overlap guard
- fix `cfgCellOffset` anchors for config pieces
- update puzzle info/counter flap behavior:
  - switch first info cell rendering to `FlipFlapDisplay` widget mode
  - disable shortest-way number animation for solution count (`useShortestWay: false`)
- add regression tests for:
  - config-piece transform overlap prevention (`flip`/`rotate`)
  - hint-based solved-state transition
  - config-cell anchor offsets

## 1.4.4+16
- refactor `PuzzleBloc`: move drag/layout/actions/solutions/session logic into separate part files
- extract piece drag/drop and collision calculations into `PuzzlePieceMovementService`
- fix solved transition when last move is a hint: set status to `solvedByUser`, stop timer correctly, show solved dialog/statistics
- add tests for movement service, drag flow, and hint-based solved-state regression

## 1.4.3+15
- stop new `ConfettiView` particles after 5 seconds while allowing active particles to finish their animation

## 1.4.2+14
- limit `ConfettiView` display to 5 seconds after puzzle completion
- prevent confetti and solved dialog when opening an already solved session from history
- show solved dialog only once per session, even after temporary unsolve/re-solve actions
- resume timer automatically when restoring an unsolved session
- keep solved session history immutable after first solve (prevent `solved -> unsolved` rewrites)
- add solved dialog metadata for level and config, with localized labels (`solvedAlertLevelLabel`, `solvedAlertConfigLabel`)

## 1.4.1+13
- make floating panel open by default on wide layouts
- keep History button visible when floating panel is open on wide layouts
- unify History/Info button paddings with other floating panel controls across web/mobile
- add History action description to "How to Play" controls section

## 1.4.0+12
- add session difficulty tracking (easy/hard) in history and persistence
- migrate `puzzle_sessions` with `difficulty` and enum-based `status` in Drift
- sync difficulty with settings when restoring a session from history
- enrich history session cards with difficulty, config type (standard/custom), and used hints count
- extend history localization keys and sort ARB files alphabetically

## 1.3.1+11
- fix history date selector theme and remove incorrect year dependency

## 1.3.0+10
- add local Drift storage for puzzle history and session persistence
- add history screen with date heatmap, resume session, and start puzzle for selected date
- improve elapsed-time handling for restored and completed sessions
- fix DateSelector edge cases including February 29 and improve history app bar icon contrast

## 1.2.1+9
- update flip-flap based solvability marker and floating menu button
- bump `flutter_flip_flap` and related dependencies
- refactor puzzle logic by extracting layout and move-history services
- refactor domain/core dependencies and solver internals (remove flutter deps from domain/core, add placement validator)

## 1.2.0+8
- update flip-flap package to a newer version
- adapt code for breaking changes in flip-flap API
- update package naming related to flap components

## 1.1.2+7
- pause timer on inactive screen
- show spent time and used hints on solved puzzle
- add swipe gesture for floating panel and tweak padding on small screens
- add "how to play" view and localize strings
- animate floating panel and cleanup unused dependency

## 1.1.1+6
- switch to updated `flip_flap_display` dependency and bump related packages

## 1.1.1+5
- add timer service with unified display for timer/solution index
- track start solving timestamp and expose timer setting
- extract flip_flap into an independent package

## 1.1.1+4
- add split-flap indicator, clean up custom painter, update analyzer settings

## 1.1.0+3
- add hint for one-piece placement (random piece from applicable solution)
- combine found solutions with user moves and highlight hinted piece
- remove redundant hint use case and tweak hint button label

## 1.0.1+2
- update Android Gradle to 8.13 and Kotlin to 2.2.20
- fix pubspec description

## 1.0.1
- add solvability settings and indicators, reduce solver calls, optimize puzzle state
- add bloc observer and show app version

## 1.0.0+1
- initial release. Support flap units
