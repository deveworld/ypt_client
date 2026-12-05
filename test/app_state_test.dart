import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ypt_client/app_state.dart';
import 'package:ypt_client/models.dart';
import 'package:ypt_client/social_auth.dart';
import 'package:ypt_client/ypt_api.dart';

final _subject = Subject(
  id: 1,
  title: 'Math',
  studyMs: 0,
  order: 0,
  colorValue: 0xFF888888,
  archived: false,
);

const _dayLog = {'sm': 0, 'rm': 0, 'mm': 0, 'ad': 0, 'dt': '2026-01-01'};

class _FakeSocialAuth extends SocialAuth {
  final SocialCredential credential;

  _FakeSocialAuth(super.provider, this.credential);

  @override
  Future<SocialCredential> authenticate() async => credential;

  @override
  void close() {}
}

void main() {
  late List<http.Request> requests;
  late bool failStop;
  late AppState state;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'jwt': 'test-jwt'});
    requests = [];
    failStop = false;
    final client = MockClient((req) async {
      requests.add(req);
      switch (req.url.path) {
        case '/study/start':
          return http.Response(jsonEncode({'s': true, 'dl': _dayLog}), 200);
        case '/study/stop':
          if (failStop) return http.Response('', 500);
          return http.Response(jsonEncode({'s': true, 'dl': _dayLog}), 200);
        case '/user/v2/reload/info':
          return http.Response(
              jsonEncode(
                  {'n': 'tester', 'ct': 'HS11', 'ss': [], 'dl': _dayLog}),
              200);
        default:
          return http.Response(jsonEncode({'s': true}), 200);
      }
    });
    state = AppState(api: YptApi(client: client));
    await state.tryAutoLogin();
  });

  tearDown(() => state.dispose());

  List<http.Request> stops() =>
      requests.where((r) => r.url.path == '/study/stop').toList();

  test('logout while studying stops the session on the server', () async {
    await state.startTimer(_subject);
    expect(state.studying, isTrue);

    await state.logout();

    expect(stops(), hasLength(1));
    expect(stops().single.headers['authorization'], 'JWT test-jwt');
    expect(state.studying, isFalse);
    expect(state.loggedIn, isFalse);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('jwt'), isNull);
  });

  test('logout without a running timer does not call study/stop', () async {
    await state.logout();

    expect(stops(), isEmpty);
    expect(state.loggedIn, isFalse);
  });

  test('logout still completes and reports when study/stop fails', () async {
    await state.startTimer(_subject);
    failStop = true;

    await state.logout();

    expect(stops(), hasLength(1));
    expect(state.studying, isFalse);
    expect(state.loggedIn, isFalse);
    expect(state.errorText, isNotNull);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('jwt'), isNull);
  });

  test('Google retries social sign-in with id_token after an error', () async {
    state.dispose();
    final retryRequests = <http.Request>[];
    final client = MockClient((request) async {
      retryRequests.add(request);
      if (request.url.path == '/user/social/sign-up-jwt') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['accessToken'] == 'AT') {
          return http.Response(jsonEncode({'s': false, 'c': 'x'}), 200);
        }
        return http.Response(
            jsonEncode({
              's': true,
              'jwt': 'google-jwt',
              'n': 'tester',
              'ct': 'HS11',
              'ss': [],
              'dl': _dayLog,
            }),
            200);
      }
      if (request.url.path == '/user/v2/reload/info') {
        return http.Response(
            jsonEncode(
                {'n': 'tester', 'ct': 'HS11', 'ss': [], 'dl': _dayLog}),
            200);
      }
      return http.Response(jsonEncode({'dl': {}, 'sbs': []}), 200);
    });
    const credential = SocialCredential(
      accessToken: 'AT',
      idToken: 'IT',
      providerId: 'g123',
      loginProvider: 'Google',
      email: 'a@b.c',
    );
    state = AppState(
      api: YptApi(client: client),
      socialAuthFactory: (provider) => _FakeSocialAuth(provider, credential),
    );

    expect(await state.socialLogin(SocialProvider.google), isTrue);

    final signups = retryRequests
        .where((request) => request.url.path == '/user/social/sign-up-jwt')
        .map((request) => jsonDecode(request.body) as Map<String, dynamic>)
        .toList();
    expect(signups, hasLength(2));
    expect(signups[0]['accessToken'], 'AT');
    expect(signups[1]['accessToken'], 'IT');
    expect(signups[1]['providerId'], 'g123');
    expect(signups[1]['loginProvider'], 'Google');
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('jwt'), 'google-jwt');
  });
}
