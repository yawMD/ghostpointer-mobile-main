/// The phone's security rules, pure: what needs Face ID / Touch ID / the passcode, when the app
/// locks itself, and the command counter the desktop uses to refuse replays.
library;

/// After unlocking, other sensitive actions don't ask again for this long.
const unlockGrace = Duration(seconds: 30);

/// The app locks itself when it comes back after being away this long.
const lockAfterAway = Duration(minutes: 1);

/// Commands that make the agent do something need the owner: approving, new tasks, Watch me runs,
/// continuing a task, messages to the agent, and turning on "Submit for me without asking".
/// Saying no, holding a countdown, stopping, and asking for the state or screens never do,
/// so stopping the agent is always one tap.
bool needsUnlock(Map<String, Object> command) => switch (command['type']) {
  'answer' => command['answer'] == 'allow-once' || command['answer'] == 'allow-for-task',
  'start' || 'run-process' || 'continue' || 'message' => true,
  'set-auto-approve' => command['isOn'] == true,
  _ => false,
};

bool isWithinGrace(DateTime? unlockedAt, DateTime now) => unlockedAt != null && now.difference(unlockedAt) < unlockGrace && !now.isBefore(unlockedAt);

bool shouldLockOnReturn(DateTime? leftAt, DateTime now) => leftAt == null || now.difference(leftAt) >= lockAfterAway || now.isBefore(leftAt);

/// The next command counter: above the last one sent and never below the clock (microseconds), so
/// it keeps rising even if the stored counter were lost.
int nextCommandSeq(int last, int nowMicroseconds) => nowMicroseconds > last ? nowMicroseconds : last + 1;
