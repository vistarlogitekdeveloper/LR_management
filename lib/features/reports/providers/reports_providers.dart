import 'dart:async';

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../../shared/models/lr_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lr/data/lr_repository.dart';
import '../../lr/providers/lr_providers.dart';
import '../data/reports_repository.dart';

final reportsRepositoryProvider = Provider<ReportsRepository>(
  (ref) => ReportsRepository(ref.watch(apiClientProvider)),
);

/// Server-side aggregates for the dashboard headline tiles. Refetches when the
/// authenticated user changes (i.e. after login).
///
/// The result is kept alive for 30 s after the last watcher disposes: a quick
/// hop from Dashboard → any other page → back to Dashboard reuses the cached
/// figures instead of re-hitting /reports/dashboard, which was the biggest
/// nav-lag on the Dashboard tile. An LR write reads them again.
final dashboardSummaryProvider = FutureProvider.autoDispose<DashboardSummary>((
  ref,
) async {
  final user = ref.watch(currentUserProvider);
  if (user == null) return const DashboardSummary();
  invalidateOnLrChange(ref);
  final link = ref.keepAlive();
  Timer(const Duration(seconds: 30), link.close);
  return ref.watch(reportsRepositoryProvider).dashboard();
});

/// Today, for the periods the Reports screen starts with. A test sets it.
final reportsTodayProvider = Provider<DateTime>((ref) => DateTime.now());

String _ymd(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Gets every LR dispatched in a date range (null: every LR), for the files the
/// app builds itself. Thousands of rows: only on a press of a button.
final lrsForExportProvider =
    Provider<Future<List<LorryReceipt>> Function(DateTimeRange? range)>((ref) {
      final repo = ref.watch(lrRepositoryProvider);
      return (range) => repo.list(
        filter: LrFilterParams(
          fromDate: range == null ? null : _ymd(range.start),
          toDate: range == null ? null : _ymd(range.end),
        ),
      );
    });

/// How many LRs an export of this range would hold, and how many there are.
final exportCountProvider = FutureProvider.autoDispose
    .family<({int inRange, int all}), DateTimeRange?>((ref, range) async {
      final repo = ref.watch(lrRepositoryProvider);
      Future<int> count(Map<String, dynamic> query) async =>
          (await repo.page(query: query, page: 1, limit: 1)).total;
      final all = count(const {});
      if (range == null) return (inRange: await all, all: await all);
      final inRange = count({
        'from_date': _ymd(range.start),
        'to_date': _ymd(range.end),
      });
      return (inRange: await inRange, all: await all);
    });
