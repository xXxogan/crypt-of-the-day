import 'dart:convert';

import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/features/account/presentation/registration_page.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _challengeId = 'c0d0bb10-116b-439a-b021-d551c2ed5bfd';
final _policy = RegistrationPolicy('test-1', Uri.parse('https://example.test/privacy'));

http.Response _challenge({String delivery = 'accepted'}) => http.Response(
  jsonEncode({'challenge_id': _challengeId, 'expires_in': 900, 'resend_after': 60, 'delivery': delivery}),
  202,
);

Future<void> _openForm(
  WidgetTester tester,
  DailyApi api, {
  Future<bool> Function(Uri)? openPolicy,
  ValueChanged<String?>? onReturn,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final email = await Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => RegistrationPage(api: api, policy: _policy, openPolicy: openPolicy),
                ),
              );
              onReturn?.call(email);
            },
            child: const Text('Open registration'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open registration'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('registration-email')), 'Player@example.test');
  await tester.enterText(find.byKey(const ValueKey('registration-password')), 'example-password');
}

Finder _field(String part) => find.byKey(ValueKey('registration-$part'));

Future<void> _tap(WidgetTester tester, String part) async {
  await tester.ensureVisible(_field(part));
  await tester.tap(_field(part));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('offers sign-in if the confirmation response was lost', (tester) async {
    final api = DailyApi(
      'https://game.test',
      MockClient(
        (request) async => switch (request.url.path) {
          '/api/auth/register/start' => _challenge(),
          '/api/auth/register/confirm' => throw http.ClientException('Confirmation response lost'),
          _ => throw StateError('Unexpected URL ${request.url}'),
        },
      ),
    );
    addTearDown(api.close);
    String? returnedEmail;
    await _openForm(tester, api, onReturn: (email) => returnedEmail = email);
    await _tap(tester, 'consent');
    await _tap(tester, 'send');
    await tester.enterText(_field('code'), '004237');
    await _tap(tester, 'confirm');
    await _tap(tester, 'sign-in');
    expect(returnedEmail, 'Player@example.test');
  });

  testWidgets('allows a new registration after the old challenge can no longer be resent', (tester) async {
    final api = DailyApi(
      'https://game.test',
      MockClient(
        (request) async => switch (request.url.path) {
          '/api/auth/register/start' => _challenge(),
          '/api/auth/register/resend' => http.Response('{"error":"invalid_code"}', 400),
          _ => throw StateError('Unexpected URL ${request.url}'),
        },
      ),
    );
    addTearDown(api.close);
    await _openForm(tester, api);
    await _tap(tester, 'consent');
    await _tap(tester, 'send');
    await tester.pump(const Duration(seconds: 61));
    await _tap(tester, 'resend');
    expect(_field('password'), findsOneWidget);
    expect(_field('send'), findsOneWidget);
  });

  testWidgets('requires consent, opens policy and confirms a leading-zero code before returning to login', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = DailyApi(
      'https://game.test',
      MockClient((request) async {
        requests.add(request);
        return switch (request.url.path) {
          '/api/auth/register/start' => _challenge(),
          '/api/auth/register/confirm' => http.Response('', 204),
          _ => throw StateError('Unexpected URL ${request.url}'),
        };
      }),
    );
    addTearDown(api.close);
    Uri? opened;
    String? returnedEmail;
    await _openForm(
      tester,
      api,
      openPolicy: (uri) async {
        opened = uri;
        return true;
      },
      onReturn: (email) => returnedEmail = email,
    );

    await _tap(tester, 'policy');
    expect(opened, _policy.url);
    await _tap(tester, 'consent-document');
    expect(opened, _policy.url.resolve('/legal/consent.html'));
    await _tap(tester, 'send');
    expect(requests, isEmpty);
    expect(find.text('Accept the personal data policy to register.'), findsOneWidget);

    await _tap(tester, 'consent');
    await tester.enterText(_field('nickname'), 'Искра');
    await _tap(tester, 'send');
    expect(jsonDecode(requests.single.body), {
      'email': 'Player@example.test',
      'nickname': 'Искра',
      'password': 'example-password',
      'consent': true,
      'policy_version': 'test-1',
    });
    expect(find.byKey(const ValueKey('registration-password')), findsNothing);
    expect(tester.widget<TextButton>(_field('resend')).onPressed, isNull);

    await tester.enterText(_field('code'), '004237');
    await _tap(tester, 'confirm');
    expect(jsonDecode(requests.last.body), {'challenge_id': _challengeId, 'code': '004237'});
    expect(returnedEmail, 'Player@example.test');
    expect(api.accountId, isNull);
  });

  testWidgets('recovers after temporary start failure and resends only after the cooldown', (tester) async {
    final requests = <http.Request>[];
    var starts = 0;
    final api = DailyApi(
      'https://game.test',
      MockClient((request) async {
        requests.add(request);
        return switch (request.url.path) {
          '/api/auth/register/start' =>
            ++starts == 1 ? http.Response('{"error":"temporarily_unavailable"}', 503) : _challenge(delivery: 'retry'),
          '/api/auth/register/resend' => _challenge(),
          _ => throw StateError('Unexpected URL ${request.url}'),
        };
      }),
    );
    addTearDown(api.close);
    await _openForm(tester, api);
    await _tap(tester, 'consent');
    await _tap(tester, 'send');
    expect(find.text('Could not reach your account. Try again.'), findsOneWidget);
    await _tap(tester, 'send');
    expect(find.text('The mail server did not accept the message. Try sending a new code.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 61));
    expect(tester.widget<TextButton>(_field('resend')).onPressed, isNotNull);
    await _tap(tester, 'resend');
    expect(jsonDecode(requests.last.body), {'challenge_id': _challengeId});
    expect(tester.widget<TextButton>(_field('resend')).onPressed, isNull);
    expect(requests.map((request) => request.url.path), [
      '/api/auth/register/start',
      '/api/auth/register/start',
      '/api/auth/register/resend',
    ]);
  });
}
