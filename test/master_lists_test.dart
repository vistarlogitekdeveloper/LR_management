// Vehicles, drivers and the other masters: loaded in few requests, reused for a
// few minutes, read again after a change, and never taken as whole when a page
// failed.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_providers.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/masters/providers/master_list_notifier.dart';
import 'package:lr_management/features/masters/providers/master_providers.dart';
import 'package:lr_management/shared/models/driver.dart';
import 'package:lr_management/shared/models/user.dart';

class _MemTokens implements TokenStorage {
  @override
  Future<void> clear() async {}
  @override
  Future<String?> readAccess() async => 'test';
  @override
  Future<String?> readRefresh() async => 'test';
  @override
  Future<void> write({required String access, required String refresh}) async {}
}

/// A server with [total] rows in every master, which gives at most [cap] rows a
/// page whatever is asked for, as the server does.
class _Server implements HttpClientAdapter {
  _Server({required this.total, required this.cap});
  int total;
  final int cap;

  /// The offset at which a request is refused, null when all is well.
  int? failAt;

  /// Holds the answers back until it completes.
  Completer<void>? hold;
  final requests = <String>[];

  int reads(String path) => requests.where((r) => r == 'GET $path').length;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    final path = options.path;
    requests.add('${options.method} $path');
    if (options.method != 'GET') {
      total++;
      return _json({
        'data': {'id': 'new', 'name': 'New', 'registration_no': 'NEW'},
      });
    }
    final from = int.parse('${options.queryParameters['cursor'] ?? 0}');
    final asked = options.queryParameters['limit'] as int;
    final to = [
      from + (asked < cap ? asked : cap),
      total,
    ].reduce((a, b) => a < b ? a : b);
    final body = {
      'data': [
        for (var i = from; i < to; i++)
          {'id': '$path/$i', 'name': 'N$i', 'registration_no': 'R$i'},
      ],
      'meta': {'next_cursor': to < total ? '$to' : null},
    };
    await hold?.future;
    if (failAt != null && from >= failAt!) return _json({'error': 'x'}, 400);
    return _json(body);
  }

  ResponseBody _json(Map<String, dynamic> body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode({'success': status == 200, ...body}),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
}

final _user = StateProvider<AppUser?>((ref) => _person('u1'));

AppUser _person(String id) => AppUser.fromJson({
  'id': id,
  'username': id,
  'name': id,
  'role': {'code': 'ADMIN', 'name': 'Admin'},
});

void main() {
  var now = DateTime(2027);

  ProviderContainer container(_Server server) {
    now = DateTime(2027);
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(
          ApiClient(_MemTokens())..dio.httpClientAdapter = server,
        ),
        currentUserProvider.overrideWith((ref) => ref.watch(_user)),
        masterClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    '1,406 vehicles: 8 requests from today\'s server, 2 from the new',
    () async {
      for (final (cap, requests) in [(200, 8), (1000, 2)]) {
        final server = _Server(total: 1406, cap: cap);
        final c = container(server);
        await c.read(vehiclesProvider.notifier).refreshIfStale();
        expect(c.read(vehiclesProvider).length, 1406);
        expect(server.reads('/vehicles'), requests);
      }
    },
  );

  test(
    'opening the screen shares the load that is already on its way',
    () async {
      final server = _Server(total: 3, cap: 200);
      final c = container(server);
      final n = c.read(vehiclesProvider.notifier); // starts to load
      await Future.wait([n.refreshIfStale(), n.refreshIfStale()]);
      expect(server.reads('/vehicles'), 1);
    },
  );

  test('a list is reused for five minutes, then read again', () async {
    final server = _Server(total: 3, cap: 200);
    final c = container(server);
    final n = c.read(driversProvider.notifier);
    await n.refreshIfStale();
    now = now.add(const Duration(minutes: 4, seconds: 59));
    await n.refreshIfStale();
    expect(server.reads('/drivers'), 1);
    now = now.add(const Duration(seconds: 2));
    await n.refreshIfStale();
    expect(server.reads('/drivers'), 2);
  });

  test('refresh() always asks the server', () async {
    final server = _Server(total: 3, cap: 200);
    final c = container(server);
    final n = c.read(driversProvider.notifier);
    await n.refreshIfStale();
    await n.refresh();
    expect(server.reads('/drivers'), 2);
  });

  test('a changed driver makes the vehicles be read again too', () async {
    // A vehicle row carries its driver's name.
    final server = _Server(total: 3, cap: 200);
    final c = container(server);
    final vehicles = c.read(vehiclesProvider.notifier);
    final drivers = c.read(driversProvider.notifier);
    await vehicles.refreshIfStale();
    await drivers.refreshIfStale();
    await drivers.update(
      const Driver(id: 'd', name: 'New', mobile: '', licenseNo: ''),
    );
    await vehicles.refreshIfStale();
    await drivers.refreshIfStale();
    expect(server.reads('/vehicles'), 2);
    expect(server.reads('/drivers'), 2);
  });

  test('a load that was under way during a change does not hide it', () async {
    final server = _Server(total: 3, cap: 200);
    final c = container(server);
    final n = c.read(driversProvider.notifier);
    server.hold = Completer<void>();
    final loading = n.refreshIfStale();
    await pumpEventQueue(); // the old rows are now on their way
    await n.add(const Driver(id: 'x', name: 'New', mobile: '', licenseNo: ''));
    server.hold!.complete();
    server.hold = null;
    await loading;
    expect(c.read(driversProvider).length, 4);
  });

  test('refresh() does not wait for an older load, which then changes '
      'nothing', () async {
    final server = _Server(total: 3, cap: 200);
    final c = container(server);
    final hold = server.hold = Completer<void>();
    final n = c.read(driversProvider.notifier);
    final opening = n.refreshIfStale();
    await pumpEventQueue();
    server.hold = null;
    server.total = 4;
    await n.refresh();
    expect(c.read(driversProvider).length, 4);
    hold.complete();
    await opening;
    expect(c.read(driversProvider).length, 4);
    await n.refreshIfStale();
    expect(server.reads('/drivers'), 2);
  });

  test('a page that fails: nothing is taken as the list, the next try reads it '
      'all', () async {
    final server = _Server(total: 500, cap: 200)..failAt = 400;
    final c = container(server);
    final n = c.read(vehiclesProvider.notifier);
    await n.refreshIfStale();
    expect(c.read(vehiclesProvider), isEmpty);

    server.failAt = null;
    await n.refreshIfStale(); // at once, not five minutes later
    expect(c.read(vehiclesProvider).length, 500);
  });

  test(
    'a refresh that fails keeps the earlier list and is tried again',
    () async {
      final server = _Server(total: 500, cap: 200);
      final c = container(server);
      final n = c.read(vehiclesProvider.notifier);
      await n.refreshIfStale();
      server.failAt = 200;
      await n.refresh();
      expect(c.read(vehiclesProvider).length, 500);
      server.failAt = null;
      final before = server.reads('/vehicles');
      await n.refreshIfStale();
      expect(server.reads('/vehicles'), greaterThan(before));
    },
  );

  test(
    'the next person to sign in does not get the last one\'s list',
    () async {
      final server = _Server(total: 3, cap: 200);
      final c = container(server);
      c.listen(vehiclesProvider, (_, _) {});
      await c.read(vehiclesProvider.notifier).refreshIfStale();
      c.read(vehiclesLoadingProvider.notifier).state = false;
      server.total = 1;
      c.read(_user.notifier).state = _person('u2');
      expect(c.read(vehiclesProvider), isEmpty);
      expect(c.read(vehiclesLoadingProvider), isTrue);
      await c.read(vehiclesProvider.notifier).refreshIfStale();
      expect(c.read(vehiclesProvider).length, 1);
      expect(server.reads('/vehicles'), 2);
    },
  );

  test(
    'signing out empties the lists and asks the server for nothing',
    () async {
      final server = _Server(total: 3, cap: 200);
      final c = container(server);
      c.listen(vehiclesProvider, (_, _) {});
      await c.read(vehiclesProvider.notifier).refreshIfStale();
      c.read(_user.notifier).state = null;
      expect(c.read(vehiclesProvider), isEmpty);
      await pumpEventQueue();
      expect(server.reads('/vehicles'), 1);
      // And the next sign-in loads by itself.
      c.read(_user.notifier).state = _person('u1');
      c.read(vehiclesProvider);
      await pumpEventQueue();
      expect(c.read(vehiclesProvider).length, 3);
    },
  );
}
