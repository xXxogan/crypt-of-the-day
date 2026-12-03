import 'game_event.dart';

enum RejectReason { notOnStairs, runOver, notAtCampfire }

sealed class ActionResult {
  const ActionResult();
}

final class Accepted extends ActionResult {
  const Accepted(this.events);

  final List<GameEvent> events;
}

final class Rejected extends ActionResult {
  const Rejected(this.reason);

  final RejectReason reason;
}
