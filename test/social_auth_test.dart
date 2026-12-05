import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ypt_client/social_auth.dart';

const _channel = MethodChannel('ypt/social_webview');
const _redirect =
    'https://yeolpumta-ko.firebaseapp.com/__/auth/handler';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('Google implicit flow returns tokens and profile', () async {
    Map<String, Object?>? channelArgs;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      channelArgs = Map<String, Object?>.from(call.arguments as Map);
      final authorizeUri = Uri.parse(channelArgs!['url']! as String);
      final state = authorizeUri.queryParameters['state'];
      return '$_redirect#state=$state&access_token=AT&id_token=IT&token_type=Bearer';
    });
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(),
          'https://openidconnect.googleapis.com/v1/userinfo');
      expect(request.headers['Authorization'], 'Bearer AT');
      return http.Response(
          jsonEncode({'sub': '123', 'email': 'a@b.c'}), 200);
    });
    final auth = SocialAuth(SocialProvider.google, client: client);
    addTearDown(auth.close);

    final credential = await auth.authenticate();

    expect(credential.providerId, 'g123');
    expect(credential.email, 'a@b.c');
    expect(credential.accessToken, 'AT');
    expect(credential.idToken, 'IT');
    expect(credential.loginProvider, 'Google');
    expect(channelArgs!['prefix'], _redirect);
    final authorizeUri = Uri.parse(channelArgs!['url']! as String);
    expect(authorizeUri.queryParameters['response_type'], 'token id_token');
    expect(authorizeUri.queryParameters['client_id'], SocialProvider.google.clientId);
    expect(authorizeUri.queryParameters['redirect_uri'], _redirect);
    expect(authorizeUri.queryParameters['nonce'],
        authorizeUri.queryParameters['state']);
  });

  test('Google implicit flow rejects a state mismatch', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      _channel,
      (_) async => '$_redirect#state=wrong&access_token=AT&id_token=IT',
    );
    final auth = SocialAuth(
      SocialProvider.google,
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(auth.close);

    await expectLater(auth.authenticate(), throwsA(isA<SocialAuthException>()));
  });

  test('Google implicit flow reports an authorization error fragment', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      _channel,
      (_) async => '$_redirect#error=access_denied',
    );
    final auth = SocialAuth(
      SocialProvider.google,
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(auth.close);

    await expectLater(
      auth.authenticate(),
      throwsA(
        isA<SocialAuthException>().having(
          (error) => error.message,
          'message',
          contains('access_denied'),
        ),
      ),
    );
  });
}
