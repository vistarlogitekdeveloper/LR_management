// The Reports "Download Excel" date range: both ends are whole days and belong
// to it, and no range means every LR. The server picks the rows (that both days
// are in is tested there, lr.integration.test.js); the app has to ask for the
// right days.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/features/lr/data/lr_repository.dart';
import 'package:lr_management/features/lr/providers/lr_providers.dart';
import 'package:lr_management/features/reports/providers/reports_providers.dart';
import 'package:lr_management/shared/models/lr_models.dart';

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

class _Repo extends LrRepository {
  _Repo() : super(ApiClient(_MemTokens()), const {});
  final exported = <Map<String, dynamic>>[];
  final counted = <Map<String, dynamic>>[];

  @override
  Future<List<LorryReceipt>> list({
    LrFilterParams filter = const LrFilterParams(),
    void Function(List<LorryReceipt> page)? onPage,
  }) async {
    exported.add(filter.toQuery());
    return const [];
  }

  @override
  Future<({List<LorryReceipt> rows, int total})> page({
    Map<String, dynamic> query = const {},
    required int page,
    int limit = 50,
  }) async {
    counted.add(query);
    return (rows: const <LorryReceipt>[], total: query.isEmpty ? 90 : 3);
  }
}

void main() {
  late _Repo repo;
  late ProviderContainer container;
  setUp(() {
    repo = _Repo();
    container = ProviderContainer(
      overrides: [lrRepositoryProvider.overrideWithValue(repo)],
    );
  });
  tearDown(() => container.dispose());

  // The end carries a time: its whole day still belongs to the range.
  final july = DateTimeRange(
    start: DateTime(2026, 7, 1),
    end: DateTime(2026, 7, 31, 9, 30),
  );
  const days = {'from_date': '2026-07-01', 'to_date': '2026-07-31'};

  test('no range exports and counts every LR', () async {
    await container.read(lrsForExportProvider)(null);
    expect(repo.exported.single, isEmpty);
    expect(await container.read(exportCountProvider(null).future), (
      inRange: 90,
      all: 90,
    ));
  });

  test('a range asks for its first and its last day, both whole', () async {
    await container.read(lrsForExportProvider)(july);
    expect(repo.exported.single, days);
    expect(await container.read(exportCountProvider(july).future), (
      inRange: 3,
      all: 90,
    ));
    expect(repo.counted, containsAll([days, isEmpty]));
  });
}
