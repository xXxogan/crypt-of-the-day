import 'package:crypt_engine/crypt_engine.dart';

import '../../../../core/network/local_attempts.dart';

class RunSummary {
  const RunSummary({
    required this.record,
    required this.status,
    required this.causeOfDeath,
    required this.depth,
    required this.kills,
    required this.score,
    required this.stateHash,
    this.dayDate,
    this.attempt,
  });

  final RunRecord record;
  final DateTime? dayDate;
  final ActiveAttempt? attempt;
  final RunStatus status;
  final MonsterKind? causeOfDeath;
  final int depth;
  final int kills;
  final int score;
  final int stateHash;
}
