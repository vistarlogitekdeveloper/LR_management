import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_providers.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/core/router/app_router.dart';
import 'package:lr_management/features/auth/screens/login_screen.dart';
import 'package:lr_management/features/shell/app_shell.dart';
import 'package:lr_management/main.dart';

/// Tokens in memory, so tests never touch platform channels.
class _Tokens extends TokenStorage {
  _Tokens(this.access) : super(const FlutterSecureStorage());
  String? access;
  @override
  Future<String?> readAccess() async => access;
  @override
  Future<String?> readRefresh() async => access;
  @override
  Future<void> write({required String access, required String refresh}) async =>
      this.access = access;
  @override
  Future<void> clear() async => access = null;
}

class _Server implements HttpClientAdapter {
  _Server({required this.temporary});
  bool temporary;
  final asked = <String>[];
  Object? sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add('${options.method} ${options.path}');
    if (options.path == '/auth/change-password') {
      sent = options.data;
      temporary = false;
    }
    final body = options.path == '/auth/me'
        ? {
            'data': {
              'user': {
                'id': 'u1',
                'username': 'made-up',
                'name': 'Made-up Person',
                'role': 'super_admin',
                'force_password_change': temporary,
              },
            },
          }
        : {'data': <Object>[]};
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Someone who signed in with the password they were handed chooses their own
/// before anything else. The server has said so since the first version
/// (`force_password_change`); the app did not listen.
void main() {
  late _Server server;
  late _Tokens tokens;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> open(
    WidgetTester tester, {
    required bool temporary,
  }) async {
    server = _Server(temporary: temporary);
    tokens = _Tokens('made-up-token');
    final client = ApiClient(tokens);
    client.dio.httpClientAdapter = server;
    final c = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        apiClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const VistarApp()),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    return c;
  }

  String place(ProviderContainer c) =>
      c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

  /// Lets what is still on its way, and its time limits, run out.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 31));
  }

  testWidgets('a temporary password: their own first, and nothing else', (
    tester,
  ) async {
    final c = await open(tester, temporary: true);
    expect(find.textContaining('Choose your own password'), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    for (final to in ['/dashboard', '/lrs', '/profile', '/login']) {
      c.read(routerProvider).go(to);
      await tester.pump();
      await tester.pump();
      expect(
        find.textContaining('Choose your own password'),
        findsOneWidget,
        reason: to,
      );
    }
    expect(server.asked, ['GET /auth/me'], reason: 'no data is asked for');
    await leave(tester);
  });

  testWidgets('chosen: they sign in with it, and are not asked again', (
    tester,
  ) async {
    final c = await open(tester, temporary: true);
    await tester.enterText(find.byType(TextFormField).at(0), 'handed-out-1');
    await tester.enterText(find.byType(TextFormField).at(1), 'my-own-22');
    await tester.enterText(find.byType(TextFormField).at(2), 'my-own-22');
    await tester.ensureVisible(find.text('Update password'));
    await tester.tap(find.text('Update password'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(server.sent, {
      'old_password': 'handed-out-1',
      'new_password': 'my-own-22',
    });
    expect(place(c), '/login');
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tokens.access, isNull);
    await leave(tester);
  });

  testWidgets('who no longer has the temporary one can leave', (tester) async {
    final c = await open(tester, temporary: true);
    expect(find.textContaining('Forgot password?'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(place(c), '/login');
    await leave(tester);
  });

  testWidgets('it fits a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, temporary: true);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('a password of their own: the app, and not this page', (
    tester,
  ) async {
    final c = await open(tester, temporary: false);
    expect(place(c), '/dashboard');
    c.read(routerProvider).go('/first-password');
    await tester.pump();
    await tester.pump();
    expect(place(c), '/dashboard');
    await leave(tester);
  });
}
