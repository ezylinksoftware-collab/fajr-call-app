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

/// Firebase (push for buddy alerts) is configured natively in
/// android/app/src/main/res/values/firebase.xml (values from
/// google-services.json). Without it, buddy alerts fall back to background
/// polling + alarms armed ahead of time.

/// Escalation: buddy 1 is alerted at the alert time, buddy 2 this much
/// later, buddy 3 after that, ... (must match fajr._step() on the server).
const Duration kEscalationStep = Duration(minutes: 2);

/// When a buddy presses "Call now", the next buddies wait this long.
const Duration kAckHold = Duration(minutes: 5);

/// Extra loud rounds on the user's own phone after the last missed call.
/// 0 = the phone goes silent and the buddies take over (user's choice).
const int kFinalRounds = 0;

/// Owner contact shown in the app.
const String kEzyLinkPhone = '+919840277270';
const String kEzyLinkPhoneLabel = '+91 98402 77270';

/// App version, filled in by the CI build from pubspec.yaml (shown in the app
/// so the user knows which APK is installed).
const String kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
const String kAppBuild = String.fromEnvironment('APP_BUILD', defaultValue: '0');

/// Always the newest APK (the in-app updater uses the same releases).
const String kDownloadUrl =
    'https://github.com/ezylinksoftware-collab/fajr-call-app/releases/latest';
