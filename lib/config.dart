/// App-wide constants.
library;

/// Free wake-up buddy server (Supabase). The publishable key is meant to be
/// public: every table is locked, and the app can only call the fajr_* RPCs,
/// which check each phone's own secret.
const String kBuddyServerUrl = 'https://biyyybzorugmvuttzhmt.supabase.co';
const String kBuddyServerKey = 'sb_publishable_sItYXgF1XDILRg2RsRSOBw_okIV1KMn';

/// Each call attempt rings for this long (length of the ring_*.mp3 files).
const int kRingSeconds = 60;

/// Gap between the end of one unanswered ring and the next attempt.
const int kRetryGapMinutes = 2;

/// Start-to-start time between attempts.
const Duration kAttemptSpacing =
    Duration(seconds: kRingSeconds + kRetryGapMinutes * 60);

/// How many days ahead alarms are kept armed (so the app keeps working even
/// if it is not opened for two weeks).
const int kDaysAhead = 14;

/// Test call alarm id (never scheduled).
const int kTestCallId = 999;

/// Background job ids (android_alarm_manager_plus).
const int kRefreshJobId = 7001;
const int kBuddyCheckJobId = 7002;

const List<int> kAttemptChoices = [3, 4, 5];
