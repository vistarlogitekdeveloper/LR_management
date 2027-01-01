// What a read sends. The browser remembers its permission check (OPTIONS) per
// address, so an address that changes with every read asks again every time.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/token_storage.dart';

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

class _Recorder implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{"success":true,"data":[]}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

void main() {
  test('the same read has the same address every time', () async {
    final adapter = _Recorder();
    final api = ApiClient(_MemTokens())..dio.httpClientAdapter = adapter;
    await api.dio.get('/vehicles', queryParameters: {'limit': 200});
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await api.dio.get('/vehicles', queryParameters: {'limit': 200});

    expect(adapter.requests[0].uri, adapter.requests[1].uri);
    expect(adapter.requests[0].uri.queryParameters, {'limit': '200'});
  });

  test('a read still tells the browser not to use its own copy', () async {
    // A server from before 31 Dec 2026 sends no Cache-Control, so the request
    // has to ask for a fresh answer itself.
    final adapter = _Recorder();
    final api = ApiClient(_MemTokens())..dio.httpClientAdapter = adapter;
    await api.dio.get('/lrs');
    expect(adapter.requests.single.headers['Cache-Control'], 'no-cache');
  });
}
