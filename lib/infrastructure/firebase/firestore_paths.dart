class FirestorePaths {
  static const String users = 'users';
  static const String publicUsers = 'publicUsers';
  static const String leaderboards = 'leaderboards';
  static const String leaderboardEntries = 'entries';
  static const String accountDeletions = 'accountDeletions';

  static String userDoc(final String uid) => '$users/$uid';
  static String userSessions(final String uid) => '${userDoc(uid)}/sessions';
  static String userConfigs(final String uid) => '${userDoc(uid)}/configs';
  static String userSolvedSolutions(final String uid) => '${userDoc(uid)}/solvedSolutions';
  static String userAssists(final String uid) => '${userDoc(uid)}/assists';

  static String publicUserDoc(final String uid) => '$publicUsers/$uid';
  static String accountDeletionDoc(final String uid) => '$accountDeletions/$uid';
  static String leaderboardEntriesOf(final String boardId) => '$leaderboards/$boardId/$leaderboardEntries';
}
