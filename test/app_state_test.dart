import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ypt_client/app_state.dart';
import 'package:ypt_client/models.dart';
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
}
