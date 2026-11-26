/// What the phone shows about its paired desktop, as a reducer: (model, event) → model.
/// The connection wrapper (lib/services/connection.dart) feeds it events; widgets only read it.
library;

import 'protocol.dart';

enum Connection { connecting, live, offline, signedOut, unpaired }

/// One picture in the slideshow: a screenshot, and where the agent then acted on it (if it did).
class Slide {
  const Slide({required this.frame, this.pointer});
  final RemoteFrame frame;
  final RemotePointer? pointer;
}

class PhoneModel {
  const PhoneModel({this.connection = Connection.connecting, this.state, this.answeredCardId, this.problem, this.seenIds = const [], this.slides = const [], this.screens, this.notice});
  final Connection connection;

  /// The desktop's latest state (null until the first arrives).
  final RemoteState? state;

  /// A card this phone answered: hidden until the desktop shows something else.
  final String? answeredCardId;
  final String? problem;

  /// Message ids already handled, newest last (a reconnect may deliver some twice).
  final List<String> seenIds;

  /// The current task's pictures, oldest first (at most 60).
  final List<Slide> slides;

  /// The desktop's screens, once asked for (New task, Watch me).
  final List<ScreenOption>? screens;

  /// Why something asked from this phone didn't happen (shown once, then dismissed).
  final RemoteNotice? notice;

  /// The pictures of the task the desktop shows now (a newer task's pictures replace these).
  List<Slide> get visibleSlides {
    final runId = state?.runId;
    return runId == null || slides.isEmpty || slides.first.frame.runId != runId ? const [] : slides;
  }

  /// The card to show: the desktop's, unless this phone just answered it.
  RemoteCard? get card {
    final card = state?.card;
    return card == null || card.id == answeredCardId ? null : card;
  }

  PhoneModel copyWith({
    Connection? connection,
    RemoteState? state,
    String? answeredCardId,
    bool clearAnswered = false,
    String? problem,
    bool clearProblem = false,
    List<String>? seenIds,
    List<Slide>? slides,
    List<ScreenOption>? screens,
    RemoteNotice? notice,
    bool clearNotice = false,
  }) => PhoneModel(
    connection: connection ?? this.connection,
    state: state ?? this.state,
    answeredCardId: clearAnswered ? null : (answeredCardId ?? this.answeredCardId),
    problem: clearProblem ? null : (problem ?? this.problem),
    seenIds: seenIds ?? this.seenIds,
    slides: slides ?? this.slides,
    screens: screens ?? this.screens,
    notice: clearNotice ? null : (notice ?? this.notice),
  );
}

sealed class PhoneEvent {
  const PhoneEvent();
}

class Connected extends PhoneEvent {
  const Connected();
}

class Disconnected extends PhoneEvent {
  const Disconnected(this.problem);
  final String? problem;
}

class SignedOut extends PhoneEvent {
  const SignedOut();
}

class Unpaired extends PhoneEvent {
  const Unpaired();
}

/// A sealed message arrived and opened to this state (messageId: the server's id, for duplicates).
class StateReceived extends PhoneEvent {
  const StateReceived(this.messageId, this.state);
  final String messageId;
  final RemoteState state;
}

/// The user answered a card here (sent to the desktop).
class CardAnswered extends PhoneEvent {
  const CardAnswered(this.cardId);
  final String cardId;
}

class FrameReceived extends PhoneEvent {
  const FrameReceived(this.messageId, this.frame);
  final String messageId;
  final RemoteFrame frame;
}

class PointerReceived extends PhoneEvent {
  const PointerReceived(this.messageId, this.pointer);
  final String messageId;
  final RemotePointer pointer;
}

class ScreensReceived extends PhoneEvent {
  const ScreensReceived(this.screens);
  final List<ScreenOption> screens;
}

class NoticeReceived extends PhoneEvent {
  const NoticeReceived(this.messageId, this.notice);
  final String messageId;
  final RemoteNotice notice;
}

class NoticeShown extends PhoneEvent {
  const NoticeShown();
}

class Problem extends PhoneEvent {
  const Problem(this.message);
  final String? message;
}

const _maximumSeen = 500;
const maximumSlides = 60;

PhoneModel advancePhone(PhoneModel model, PhoneEvent event) => switch (event) {
  Connected() => model.copyWith(connection: Connection.live, clearProblem: true),
  Disconnected(:final problem) => model.copyWith(connection: Connection.offline, problem: problem),
  SignedOut() => model.copyWith(connection: Connection.signedOut),
  Unpaired() => PhoneModel(connection: Connection.unpaired, seenIds: model.seenIds),
  Problem(:final message) => message == null ? model.copyWith(clearProblem: true) : model.copyWith(problem: message),
  CardAnswered(:final cardId) => model.copyWith(answeredCardId: cardId),
  StateReceived(:final messageId, :final state) => _receive(model, messageId, state),
  FrameReceived(:final messageId, :final frame) => _seen(model, messageId) ?? _addFrame(model, messageId, frame),
  PointerReceived(:final messageId, :final pointer) => _seen(model, messageId) ?? _addPointer(model, messageId, pointer),
  ScreensReceived(:final screens) => model.copyWith(screens: screens),
  NoticeReceived(:final messageId, :final notice) => _seen(model, messageId) ?? model.copyWith(seenIds: _remember(model, messageId), notice: notice),
  NoticeShown() => model.copyWith(clearNotice: true),
};

PhoneModel? _seen(PhoneModel model, String messageId) => model.seenIds.contains(messageId) ? model : null;

List<String> _remember(PhoneModel model, String messageId) {
  final seen = [...model.seenIds, messageId];
  return seen.length > _maximumSeen ? seen.sublist(seen.length - _maximumSeen) : seen;
}

List<Slide> _capped(List<Slide> slides) => slides.length > maximumSlides ? slides.sublist(slides.length - maximumSlides) : slides;

/// A new task's first picture starts a new slideshow.
PhoneModel _addFrame(PhoneModel model, String messageId, RemoteFrame frame) {
  final isSameRun = model.slides.isNotEmpty && model.slides.first.frame.runId == frame.runId;
  return model.copyWith(seenIds: _remember(model, messageId), slides: _capped([if (isSameRun) ...model.slides, Slide(frame: frame)]));
}

/// The point goes on the last picture; a second action on the same picture repeats it with the new point.
PhoneModel _addPointer(PhoneModel model, String messageId, RemotePointer pointer) {
  final seen = _remember(model, messageId);
  if (model.slides.isEmpty || model.slides.last.frame.runId != pointer.runId) return model.copyWith(seenIds: seen);
  final last = model.slides.last;
  final slides = last.pointer == null
      ? [...model.slides.sublist(0, model.slides.length - 1), Slide(frame: last.frame, pointer: pointer)]
      : [...model.slides, Slide(frame: last.frame, pointer: pointer)];
  return model.copyWith(seenIds: seen, slides: _capped(slides));
}

PhoneModel _receive(PhoneModel model, String messageId, RemoteState state) {
  if (model.seenIds.contains(messageId)) return model;
  final seen = [...model.seenIds, messageId];
  final trimmed = seen.length > _maximumSeen ? seen.sublist(seen.length - _maximumSeen) : seen;
  final current = model.state;
  // An older state that arrived late (or a replay) never replaces a newer one.
  if (current != null && state.sentAt < current.sentAt) return model.copyWith(seenIds: trimmed);
  // The desktop moved on from the card this phone answered: show whatever it shows now.
  final keepAnswered = model.answeredCardId != null && state.card?.id == model.answeredCardId;
  return model.copyWith(state: state, seenIds: trimmed, answeredCardId: keepAnswered ? model.answeredCardId : null, clearAnswered: !keepAnswered);
}
