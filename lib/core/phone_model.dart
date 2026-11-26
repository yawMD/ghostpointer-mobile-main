/// What the phone shows about its paired desktop, as a reducer: (model, event) → model.
/// The connection wrapper (lib/services/connection.dart) feeds it events; widgets only read it.
library;

import 'protocol.dart';

enum Connection { connecting, live, offline, signedOut, unpaired }

class PhoneModel {
  const PhoneModel({this.connection = Connection.connecting, this.state, this.answeredCardId, this.problem, this.seenIds = const []});
  final Connection connection;

  /// The desktop's latest state (null until the first arrives).
  final RemoteState? state;

  /// A card this phone answered: hidden until the desktop shows something else.
  final String? answeredCardId;
  final String? problem;

  /// Message ids already handled, newest last (a reconnect may deliver some twice).
  final List<String> seenIds;

  /// The card to show: the desktop's, unless this phone just answered it.
  RemoteCard? get card {
    final card = state?.card;
    return card == null || card.id == answeredCardId ? null : card;
  }

  PhoneModel copyWith({Connection? connection, RemoteState? state, String? answeredCardId, bool clearAnswered = false, String? problem, bool clearProblem = false, List<String>? seenIds}) => PhoneModel(
    connection: connection ?? this.connection,
    state: state ?? this.state,
    answeredCardId: clearAnswered ? null : (answeredCardId ?? this.answeredCardId),
    problem: clearProblem ? null : (problem ?? this.problem),
    seenIds: seenIds ?? this.seenIds,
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

class Problem extends PhoneEvent {
  const Problem(this.message);
  final String? message;
}

const _maximumSeen = 500;

PhoneModel advancePhone(PhoneModel model, PhoneEvent event) => switch (event) {
  Connected() => model.copyWith(connection: Connection.live, clearProblem: true),
  Disconnected(:final problem) => model.copyWith(connection: Connection.offline, problem: problem),
  SignedOut() => model.copyWith(connection: Connection.signedOut),
  Unpaired() => PhoneModel(connection: Connection.unpaired, seenIds: model.seenIds),
  Problem(:final message) => message == null ? model.copyWith(clearProblem: true) : model.copyWith(problem: message),
  CardAnswered(:final cardId) => model.copyWith(answeredCardId: cardId),
  StateReceived(:final messageId, :final state) => _receive(model, messageId, state),
};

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
