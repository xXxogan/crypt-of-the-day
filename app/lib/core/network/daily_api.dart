import 'dart:async';
import 'dart:convert';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../features/menu/data/models/day_seed.dart';
import '../../features/menu/data/repositories/day_error.dart';
import '../../features/menu/data/repositories/day_repository.dart';
import 'grave_reactions.dart';
import 'session_transport.dart';

final class DailyApi implements DayRepository {
  DailyApi(this._baseUrl, this._client, {SessionTransport? session})
    : _session = session ?? sessionTransport(_baseUrl, client: _client);

  static const _timeout = Duration(seconds: 8);
  static final _hashPattern = RegExp(r'^[0-9A-F]{8}$');

  final String _baseUrl;
  final http.Client _client;
  final SessionTransport _session;
  final _account = ValueNotifier<String?>(null);
  _Access? _sessionAccess;
  Future<_Access?>? _refreshing;
  bool _closed = false;

  _Access? get _access => _sessionAccess;
  set _access(_Access? access) {
    _sessionAccess = access;
    if (!_closed) _account.value = access?.accountId;
  }

  String get serverKey => _baseUrl.replaceFirst(RegExp(r'/+$'), '');
  String? get accountId => _access?.accountId;
  ValueListenable<String?> get account => _account;

  void close() {
    if (_closed) return;
    _closed = true;
    _account.dispose();
    if (!identical(_session.client, _client)) _session.client.close();
    _client.close();
  }

  Future<String?> restoreSession() async => (await _refresh())?.accountId;

  Future<void> login(String username, String password) async {
    _access = await _changeSession(
      () async => _readAccess(
        await _request('/api/auth/login', auth: true, body: {'username': username, 'password': password}),
      ),
    );
  }

  Future<void> logout() async {
    await _changeSession(() => _request('/api/auth/logout', auth: true, body: const {}, successCodes: const {204}));
    _access = null;
  }

  Future<void> deleteAccount(String password) async {
    await _authorized(
      '/api/auth/account/delete',
      body: {'password': password},
      successCodes: const {204},
      endsSession: true,
    );
  }

  Future<AccountDetails> accountDetails() async {
    final payload = await _authorized('/api/auth/account');
    if (payload case {
      'email_verified': final bool verified,
      'email_hint': final String? hint,
      'password_change_enabled': final bool passwordChangeEnabled,
    }) {
      return AccountDetails(verified, hint, passwordChangeEnabled);
    }
    throw const DailyApiError();
  }

  Future<RegistrationChallenge> startPasswordChange() async => _readEmailChallenge(
    await _authorized('/api/auth/password/start', body: const {}, sessionHeader: true, successCodes: const {202}),
  );

  Future<RegistrationChallenge> resendPasswordChange(String challengeId) async => _readEmailChallenge(
    await _authorized(
      '/api/auth/password/resend',
      body: {'challenge_id': challengeId},
      sessionHeader: true,
      successCodes: const {202},
    ),
  );

  Future<void> confirmPasswordChange(String challengeId, String code, String newPassword) async {
    await _authorized(
      '/api/auth/password/confirm',
      body: {'challenge_id': challengeId, 'code': code, 'new_password': newPassword},
      successCodes: const {204},
      endsSession: true,
    );
  }

  Future<RegistrationPolicy?> registrationPolicy() async {
    final payload = await _request('/api/auth/policy');
    if (payload case {'registration_enabled': false}) return null;
    if (payload case {
      'registration_enabled': true,
      'policy': {'version': final String version, 'url': final String url},
    }) {
      final uri = Uri.tryParse(url);
      if (version.isNotEmpty && uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
        return RegistrationPolicy(version, uri);
      }
    }
    throw const DailyApiError();
  }

  Future<RegistrationChallenge> startRegistration(
    String email,
    String password,
    String policyVersion, {
    required bool consent,
    String nickname = '',
  }) => _requestRegistrationChallenge('/api/auth/register/start', {
    'email': email,
    'password': password,
    'consent': consent,
    'policy_version': policyVersion,
    if (nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
  });

  Future<RegistrationChallenge> resendRegistration(String challengeId) =>
      _requestRegistrationChallenge('/api/auth/register/resend', {'challenge_id': challengeId});

  Future<void> confirmRegistration(String challengeId, String code) async {
    await _request(
      '/api/auth/register/confirm',
      body: {'challenge_id': challengeId, 'code': code},
      successCodes: const {204},
      sessionHeader: true,
    );
  }

  Future<RegistrationChallenge> _requestRegistrationChallenge(String path, Map<String, Object> body) async {
    final payload = await _request(path, body: body, successCodes: const {202}, sessionHeader: true);
    return _readEmailChallenge(payload);
  }

  static RegistrationChallenge _readEmailChallenge(Map<String, dynamic> payload) {
    if (payload
        case {
          'challenge_id': final String id,
          'expires_in': final int expiresIn,
          'resend_after': final int resendAfter,
          'delivery': final String delivery,
        }
        when id.isNotEmpty && expiresIn > 0 && resendAfter >= 0 && (delivery == 'accepted' || delivery == 'retry')) {
      return RegistrationChallenge(id, resendAfter, delivery == 'accepted');
    }
    throw const DailyApiError();
  }

  Future<T> _changeSession<T>(Future<T> Function() exchange) async {
    try {
      return await _session.changeSession(exchange);
    } on DailyApiError {
      rethrow;
    } on Object {
      throw const DailyApiError();
    }
  }

  Future<DailyAttempt?> findAttempt(DateTime date) async {
    final day = _dateKey(date);
    final response = await _authorized('/api/attempts', query: {'date': day});
    if (response case {'attempt': final value}) return value == null ? null : _readAttempt(value, day);
    throw const DailyApiError();
  }

  Future<({DailyAttempt attempt, bool canInitialize})> startAttempt(DateTime date, String startKey) async {
    final day = _dateKey(date);
    final response = await _authorized(
      '/api/attempts',
      body: {'date': day, 'start_key': startKey},
      successCodes: const {200, 201},
    );
    if (response case {'attempt': final value, 'can_initialize': final bool canInitialize}) {
      return (attempt: _readAttempt(value, day), canInitialize: canInitialize);
    }
    throw const DailyApiError();
  }

  @override
  Future<DaySeed> getToday() async {
    try {
      final payload = await _request('/api/day');
      if (payload case {'date': final String date, 'seed': final int seed, 'rules': final int version}
          when version == RunRecord.formatVersion && seed >= 0 && seed <= 0xFFFFFFFF) {
        final parsed = DateTime.tryParse('${date}T00:00:00Z');
        if (parsed != null && date.length == 10 && _dateKey(parsed) == date) {
          return DaySeed(date: parsed, seed: seed);
        }
      }
    } on DailyApiError {
      throw const DayUnavailableError();
    }
    throw const DayUnavailableError();
  }

  Future<VerifiedRun> submit(DateTime date, String record, {String? attemptId}) async {
    final day = _dateKey(date);
    final payload = await (attemptId == null
        ? _request('/api/runs', body: {'date': day, 'record': record}, successCodes: const {200, 201})
        : _authorized('/api/runs', body: {'attempt_id': attemptId, 'record': record}, successCodes: const {200, 201}));
    return _verifiedRun(payload, day);
  }

  Future<List<VerifiedRun>> leaderboard(DateTime date) async {
    final day = _dateKey(date);
    final payload = await _request('/api/leaderboard', query: {'date': day});
    if (payload case {'date': final String responseDay, 'runs': final List<Object?> runs} when responseDay == day) {
      return [for (final run in runs.take(10)) _verifiedRun(run, day)];
    }
    throw const DailyApiError();
  }

  Future<MonthHistory> monthHistory(DateTime month) async {
    final first = DateTime.utc(month.year, month.month);
    final key = _dateKey(first).substring(0, 7);
    final payload = await _authorized('/api/history', query: {'month': key});
    if (payload
        case {
          'month': final String returnedMonth,
          'today': final String rawToday,
          'account_since': final String rawSince,
          'days': final List<Object?> days,
        }
        when returnedMonth == key) {
      final today = _historyDate(rawToday);
      final since = _historyDate(rawSince);
      final last = DateTime.utc(first.year, first.month + 1);
      if (first.isAfter(today) || !last.isAfter(since) || today.isBefore(since) || days.length > 31) {
        throw const DailyApiError();
      }
      final attempts = <DateTime, VerifiedRun?>{};
      for (final entry in days) {
        if (entry case {'date': final String rawDate, 'status': final String status, 'result': final Object? result}) {
          final date = _historyDate(rawDate);
          if (date.isBefore(first) ||
              !date.isBefore(last) ||
              date.isBefore(since) ||
              date.isAfter(today) ||
              attempts.containsKey(date)) {
            throw const DailyApiError();
          }
          attempts[date] = switch ((status, result)) {
            ('open', null) => null,
            ('verified', final Object run) => _verifiedRun(run, rawDate),
            _ => throw const DailyApiError(),
          };
        } else {
          throw const DailyApiError();
        }
      }
      return MonthHistory(first, today, since, Map.unmodifiable(attempts));
    }
    throw const DailyApiError();
  }

  static DateTime _historyDate(String raw) {
    final date = DateTime.tryParse('${raw}T00:00:00Z');
    if (raw.length == 10 && date != null && raw == _dateKey(date)) return date;
    throw const DailyApiError();
  }

  Future<DailyReplay> replay(DateTime date, int runId) async {
    final payload = await _authorized('/api/runs/$runId/replay');
    if (payload
        case {
          'run': final Object runData,
          'seed': final int seed,
          'rules': final int version,
          'record': final String encoded,
        }
        when version == RunRecord.formatVersion && encoded.length <= 10011 && seed >= 0 && seed <= 0xFFFFFFFF) {
      final run = _verifiedRun(runData, _dateKey(date));
      try {
        final record = RunRecord.decode(encoded);
        if (run.id == runId && record.daySeed == seed && record.actions.isNotEmpty && record.encode() == encoded) {
          return DailyReplay(run, record);
        }
      } on FormatException {
        throw const DailyApiError(code: 'replay_unavailable');
      }
    }
    throw const DailyApiError(code: 'replay_unavailable');
  }

  Future<({bool canPublish, DailyGrave? grave})> graveStatus(DateTime date, int floor, int runId) async {
    final payload = await _authorized('/api/runs/$runId/grave');
    if (payload case {'can_publish': final bool canPublish, 'grave': final grave}) {
      if (grave == null) return (canPublish: canPublish, grave: null);
      if (_isLegacyGrave(grave)) return (canPublish: false, grave: null);
      if (!canPublish) return (canPublish: false, grave: _readGrave(grave, _dateKey(date), floor));
    }
    throw const DailyApiError();
  }

  Future<DailyGrave> publishGrave(DateTime date, int floor, int runId, String message) async {
    if (!graveReactions.contains(message)) throw const DailyApiError(code: 'invalid_message');
    final payload = await _authorized(
      '/api/runs/$runId/grave',
      body: {'message': message},
      successCodes: const {200, 201},
    );
    return _readGrave(payload, _dateKey(date), floor);
  }

  Future<List<DailyGrave>> graves(DateTime date, int floor) async {
    final day = _dateKey(date);
    final payload = await _authorized('/api/graves', query: {'date': day, 'floor': '$floor'});
    if (payload
        case {'date': final String responseDay, 'floor': final int responseFloor, 'graves': final List<Object?> items}
        when responseDay == day && responseFloor == floor && items.length <= 100) {
      return [
        for (final item in items)
          if (!_isLegacyGrave(item)) _readGrave(item, day, floor),
      ];
    }
    throw const DailyApiError();
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, String>? query,
    Map<String, Object>? body,
    Set<int> successCodes = const {200},
    String? accessToken,
    bool auth = false,
    bool sessionHeader = false,
  }) async {
    try {
      final base = Uri.tryParse(_baseUrl);
      if (base == null || (base.scheme != 'http' && base.scheme != 'https') || base.host.isEmpty) {
        throw const DailyApiError();
      }
      final prefix = base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path;
      final uri = base.resolve('$prefix$path').replace(queryParameters: query);
      final client = auth ? _session.client : _client;
      final headers = {
        if (body != null) 'content-type': 'application/json',
        if (accessToken != null) 'authorization': 'Bearer $accessToken',
        if (auth || sessionHeader) 'x-crypt-session': '1',
      };
      final response =
          await (body == null
                  ? client.get(uri, headers: headers)
                  : client.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(_timeout);
      if (successCodes.contains(response.statusCode)) {
        if (response.statusCode == 204) return {};
        final payload = jsonDecode(utf8.decode(response.bodyBytes));
        if (payload is Map<String, dynamic>) return payload;
      } else {
        var code = '';
        try {
          if (jsonDecode(utf8.decode(response.bodyBytes)) case {'error': final String value}) code = value;
        } on FormatException {
          // The HTTP status still identifies the failure.
        }
        throw DailyApiError(
          status: response.statusCode,
          code: code,
          retryAfter: int.tryParse(response.headers['retry-after'] ?? ''),
        );
      }
    } on FormatException {
      throw const DailyApiError();
    } on http.ClientException {
      throw const DailyApiError();
    } on TimeoutException {
      throw const DailyApiError();
    }
    throw const DailyApiError();
  }

  Future<Map<String, dynamic>> _authorized(
    String path, {
    Map<String, String>? query,
    Map<String, String>? body,
    Set<int> successCodes = const {200},
    bool sessionHeader = false,
    bool endsSession = false,
  }) async {
    var access = _access;
    final expectedOwner = access?.accountId;
    if (access == null || !access.expiresAt.isAfter(DateTime.now().add(const Duration(seconds: 15)))) {
      access = await _refresh();
    }
    if (access == null || (expectedOwner != null && expectedOwner != access.accountId)) {
      throw const DailyApiError(status: 401);
    }
    Future<Map<String, dynamic>> send(_Access session) {
      if (endsSession) {
        return _changeSession(() async {
          if (_access?.accountId != session.accountId) throw const DailyApiError(status: 401);
          final result = await _request(
            path,
            body: body,
            successCodes: successCodes,
            accessToken: session.token,
            auth: true,
          );
          _access = null;
          return result;
        });
      }
      return _request(
        path,
        query: query,
        body: body,
        successCodes: successCodes,
        accessToken: session.token,
        sessionHeader: sessionHeader,
      );
    }

    try {
      return await send(access);
    } on DailyApiError catch (error) {
      if (error.status != 401) rethrow;
      final renewed = identical(_access, access) ? await _refresh() : _access;
      if (renewed == null || renewed.accountId != access.accountId) rethrow;
      return send(renewed);
    }
  }

  Future<_Access?> _refresh() async {
    if (_refreshing case final pending?) return pending;
    final pending = _refreshOnce();
    _refreshing = pending;
    try {
      return await pending;
    } finally {
      _refreshing = null;
    }
  }

  Future<_Access?> _refreshOnce() async {
    try {
      for (var retry = 0; retry < 2; retry++) {
        final result = await _session.refresh<({_Access? access, bool conflict})>((id) async {
          try {
            final access = _readAccess(await _request('/api/auth/refresh', auth: true, body: {'refresh_id': id}));
            return (access: access, conflict: false);
          } on DailyApiError catch (failure) {
            if (failure.status == 401) return (access: null, conflict: false);
            if (failure.code == 'refresh_conflict') return (access: null, conflict: true);
            rethrow;
          }
        });
        if (!result.conflict) return _access = result.access;
      }
      throw const DailyApiError(status: 409, code: 'refresh_conflict');
    } on DailyApiError {
      rethrow;
    } on Object {
      throw const DailyApiError();
    }
  }

  static _Access _readAccess(Object? payload) {
    if (payload
        case {'access_token': final String token, 'expires_in': final int expires, 'account_id': final String accountId}
        when token.isNotEmpty && expires > 0 && accountId.isNotEmpty) {
      return _Access(token, accountId, DateTime.now().add(Duration(seconds: expires)));
    }
    throw const DailyApiError();
  }

  static DailyAttempt _readAttempt(Object? payload, String day) {
    if (payload
        case {
          'id': final String id,
          'date': final String date,
          'seed': final int seed,
          'rules': final int version,
          'status': final String status,
          'result': final Object? result,
        }
        when version == RunRecord.formatVersion && date == day && seed >= 0 && seed <= 0xffffffff) {
      if (status == 'open' && result == null || status == 'verified' && result != null) {
        return DailyAttempt(
          id,
          DateTime.parse('${date}T00:00:00Z'),
          seed,
          result: result == null ? null : _verifiedRun(result, day),
        );
      }
    }
    throw const DailyApiError();
  }

  static String _dateKey(DateTime date) => date.toUtc().toIso8601String().split('T').first;

  static bool _isLegacyGrave(Object? payload) =>
      payload is Map && payload['message'] is String && !graveReactions.contains(payload['message']);

  static DailyGrave _readGrave(Object? payload, String day, int floor) {
    if (payload
        case {
          'id': final int id,
          'date': final String date,
          'floor': final int reportedFloor,
          'x': final int x,
          'y': final int y,
          'message': final String message,
        }
        when id > 0 &&
            date == day &&
            floor == reportedFloor &&
            x >= 0 &&
            x < FloorMap.width &&
            y >= 0 &&
            y < FloorMap.height &&
            graveReactions.contains(message)) {
      return DailyGrave(
        id: id,
        date: DateTime.parse('${day}T00:00:00Z'),
        floor: floor,
        pos: Pos(x, y),
        message: message,
      );
    }
    throw const DailyApiError();
  }

  static VerifiedRun _verifiedRun(Object? payload, String day) {
    if (payload
        case {
          'id': final int id,
          'date': final String date,
          'score': final int score,
          'depth': final int depth,
          'kills': final int kills,
          'status': final String status,
          'state_hash': final String stateHash,
        }
        when date == day && _hashPattern.hasMatch(stateHash)) {
      final outcome = switch (status) {
        'dead' => RunStatus.dead,
        'escaped' => RunStatus.escaped,
        _ => throw const DailyApiError(),
      };
      return VerifiedRun(id: id, score: score, depth: depth, kills: kills, status: outcome, stateHash: stateHash);
    }
    throw const DailyApiError();
  }
}

final class DailyApiError implements Exception {
  const DailyApiError({this.status, this.code = '', this.retryAfter});

  final int? status;
  final String code;
  final int? retryAfter;
}

final class RegistrationPolicy {
  const RegistrationPolicy(this.version, this.url);

  final String version;
  final Uri url;
}

final class AccountDetails {
  const AccountDetails(this.emailVerified, this.emailHint, this.passwordChangeEnabled);

  final bool emailVerified;
  final String? emailHint;
  final bool passwordChangeEnabled;
}

final class MonthHistory {
  const MonthHistory(this.month, this.today, this.accountSince, this.attempts);

  final DateTime month;
  final DateTime today;
  final DateTime accountSince;
  // A dated entry with a null result represents an open attempt.
  final Map<DateTime, VerifiedRun?> attempts;
}

final class RegistrationChallenge {
  const RegistrationChallenge(this.id, this.resendAfter, this.delivered);

  final String id;
  final int resendAfter;
  final bool delivered;
}

final class _Access {
  const _Access(this.token, this.accountId, this.expiresAt);

  final String token;
  final String accountId;
  final DateTime expiresAt;
}

final class DailyAttempt {
  const DailyAttempt(this.id, this.date, this.seed, {this.result});

  final String id;
  final DateTime date;
  final int seed;
  final VerifiedRun? result;
}

final class DailyReplay {
  const DailyReplay(this.run, this.record);

  final VerifiedRun run;
  final RunRecord record;
}

final class DailyGrave {
  const DailyGrave({
    required this.id,
    required this.date,
    required this.floor,
    required this.pos,
    required this.message,
  });

  final int id;
  final DateTime date;
  final int floor;
  final Pos pos;
  final String message;
}

final class VerifiedRun {
  const VerifiedRun({
    required this.id,
    required this.score,
    required this.depth,
    required this.kills,
    required this.status,
    required this.stateHash,
  });

  final int id;
  final int score;
  final int depth;
  final int kills;
  final RunStatus status;
  final String stateHash;
}
