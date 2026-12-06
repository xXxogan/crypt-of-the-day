import 'dart:convert';
import 'dart:math' as math;

import 'package:crypt_engine/crypt_engine.dart';

import 'attempt_storage.dart';
import 'attempt_storage_memory.dart'
    if (dart.library.io) 'attempt_storage_native.dart'
    if (dart.library.js_interop) 'attempt_storage_web.dart'
    as platform;
import 'daily_api.dart';
import 'request_id.dart';

export 'attempt_storage.dart';

final class LocalAttempts {
  LocalAttempts(this._server, {AttemptStorage? storage}) : _storage = storage ?? platform.createAttemptStorage();

  final String _server;
  final AttemptStorage _storage;

  String _key(String owner, DateTime date) =>
      jsonEncode([RunRecord.formatVersion, _server, owner, date.toUtc().toIso8601String()]);

  Future<List<DateTime>> previousDates(String owner, DateTime today) async {
    final dates = <DateTime>[];
    for (final key in await _storage.keys()) {
      if (_decode(key) case [RunRecord.formatVersion, final String server, final String account, final String value]
          when server == _server && account == owner) {
        final date = DateTime.tryParse(value);
        if (date != null && date.isBefore(today)) dates.add(date);
      }
    }
    return dates..sort((left, right) => right.compareTo(left));
  }

  Future<void> discardIntent(String owner, DateTime date, String startKey) async {
    await _storage.replace(_key(owner, date), expected: jsonEncode({'start_key': startKey}), value: null);
  }

  Future<void> clearAccount(String owner) async {
    for (final key in await _storage.keys()) {
      if (_decode(key) case [final int _, final String server, final String account, final String _]
          when server == _server && account == owner) {
        var value = await _storage.read(key);
        while (value != null && !await _storage.replace(key, expected: value, value: null)) {
          value = await _storage.read(key);
        }
      }
    }
  }

  Future<String?> intent(String owner, DateTime day, {bool create = true}) async {
    final key = _key(owner, day);
    final raw = await _storage.read(key);
    if (raw != null) {
      if (_decode(raw) case {'start_key': final String intent}) return intent;
      return null;
    }
    if (!create) return null;
    final intent = requestId();
    if (await _storage.replace(key, expected: null, value: jsonEncode({'start_key': intent}))) return intent;
    return this.intent(owner, day, create: false);
  }

  Future<ActiveAttempt> open(String owner, DailyAttempt attempt, {String? startKey}) async {
    final key = _key(owner, attempt.date);
    final raw = await _storage.read(key);
    if (raw == null) throw const MissingAttemptError();
    final initial = _decode(raw);
    if (initial case {'start_key': final String intent}) {
      if (startKey != intent) throw const MissingAttemptError();
      final session = GameSession.start(attempt.seed);
      final checkpoint = ActiveAttempt._(_storage, key, owner, attempt, raw, 0);
      await checkpoint._persist(session, 0);
      return checkpoint;
    }
    if (initial case {'revision': final int revision} when revision >= 0) {
      return ActiveAttempt._(_storage, key, owner, attempt, raw, revision)..restore();
    }
    throw const AttemptStorageError();
  }
}

final class ActiveAttempt {
  ActiveAttempt._(this._storage, this._key, this.owner, this.attempt, this._raw, this._revision);

  final AttemptStorage _storage;
  final String _key;
  final String owner;
  final DailyAttempt attempt;
  String _raw;
  int _revision;

  ({GameSession session, List<GameEvent> events}) restore() {
    try {
      final data = _decode(_raw);
      if (data
          case {
            'version': 1,
            'attempt': final String id,
            'date': final String date,
            'revision': final int revision,
            'record': final String record,
            'commands': final int commands,
            'state_hash': final int hash,
            'status': final String status,
          }
          when id == attempt.id && date == attempt.date.toIso8601String() && revision == _revision) {
        final run = RunRecord.decode(record);
        if (run.daySeed != attempt.seed || run.actions.length != commands) {
          throw const AttemptStorageError();
        }
        final session = GameSession.start(run.daySeed);
        final events = <GameEvent>[];
        for (final action in run.actions) {
          if (session.apply(action) case Accepted(events: final added)) {
            events.addAll(added);
            if (events.length > 50) events.removeRange(0, math.max(0, events.length - 50));
          } else {
            throw const AttemptStorageError();
          }
        }
        if (session.stateHash() == hash && _status(session) == status) return (session: session, events: events);
      }
    } on FormatException {
      throw const AttemptStorageError();
    }
    throw const AttemptStorageError();
  }

  Future<void> save(GameSession session) => _persist(session, _revision + 1);

  Future<void> clear() async {
    await _storage.replace(_key, expected: _raw, value: null);
  }

  Future<void> _persist(GameSession session, int revision) async {
    final state = session.state;
    if (state.daySeed != attempt.seed || state.turn != revision) {
      throw const AttemptStorageError();
    }
    final value = jsonEncode({
      'version': 1,
      'attempt': attempt.id,
      'date': attempt.date.toIso8601String(),
      'revision': revision,
      'record': RunRecord(attempt.seed, session.log).encode(),
      'commands': state.turn,
      'state_hash': session.stateHash(),
      'status': _status(session),
    });
    if (!await _storage.replace(_key, expected: _raw, value: value)) throw const AttemptStorageError();
    _raw = value;
    _revision = revision;
  }

  static String _status(GameSession session) =>
      session.state.status == RunStatus.playing ? 'playing' : 'pending_submission';
}

Object? _decode(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException {
    throw const AttemptStorageError();
  }
}
