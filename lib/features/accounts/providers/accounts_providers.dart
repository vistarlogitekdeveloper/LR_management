import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/lr_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lr/providers/lr_pages_provider.dart';
import '../../lr/providers/lr_providers.dart';

/// The filter chips of Accounts & Billing.
enum PayFilter {
  all('All', null),
  awaitingAdvance('Awaiting Advance', 'awaiting_advance'),
  awaitingBalance('Awaiting Balance', 'awaiting_balance'),

  /// The operator uploaded the POD and asked for the balance (a subset of
  /// Awaiting Balance, which still lists them too).
  balanceRequested('Balance Requested', 'balance_requested'),
  paid('Paid', 'paid');

  const PayFilter(this.label, this.code);
  final String label;

  /// The server's name for it (GET /lrs?pay=).
  final String? code;

  /// The same rule for an LR written in this app. Accounts pays the
  /// transporter, so the state is told by the transporter freight (the LR's
  /// advance % up front, the rest against POD), not by the customer's total.
  bool matches(LorryReceipt lr) {
    final freight = lr.freight.freight;
    final advance = lr.freight.advance;
    return switch (this) {
      PayFilter.all => true,
      PayFilter.awaitingAdvance => advance <= 0 && freight > 0,
      PayFilter.awaitingBalance => advance > 0 && freight - advance > 0.01,
      PayFilter.balanceRequested => lr.isBalanceRequested,
      PayFilter.paid => freight > 0 && freight - advance <= 0.01,
    };
  }
}

final accountsFilterProvider = StateProvider<PayFilter>((ref) => PayFilter.all);

/// Free-text search over the payment list (LR no / party / vehicle / route /
/// transporter).
final accountsSearchProvider = StateProvider<String>((ref) => '');

/// Optional date-range filter on the LR date. null = no date filter (a single
/// day is a range with the same start & end).
final accountsDateRangeProvider = StateProvider<DateTimeRange?>((ref) => null);

/// Region filter (region_id). null = all regions.
final accountsRegionProvider = StateProvider<String?>((ref) => null);

/// The LRs an ops user "sent for payment", newest LR date first, as the chips,
/// the search, the dates and the region narrow them down. A page at a time; the
/// totals above the list are [paymentsSummaryProvider]'s.
final accountsPagesProvider = StateNotifierProvider<LrPagesNotifier, LrPages>((
  ref,
) {
  // Another user's rows must never stay on screen.
  ref.watch(currentUserProvider.select((u) => u?.id));
  ({
    LrFilter filter,
    Map<String, dynamic> also,
    bool Function(LorryReceipt lr) matches,
  })
  question() {
    final pay = ref.read(accountsFilterProvider);
    final range = ref.read(accountsDateRangeProvider);
    return (
      filter: LrFilter(
        query: ref.read(accountsSearchProvider),
        region: ref.read(accountsRegionProvider),
        fromDate: range?.start,
        toDate: range?.end,
      ),
      also: {
        'sent_for_payment': 'true',
        'search_transporter': 'true',
        'pay': ?pay.code,
      },
      matches: (lr) => lr.sentForPayment && pay.matches(lr),
    );
  }

  final first = question();
  final notifier = LrPagesNotifier(
    ref.watch(lrRepositoryProvider),
    first.filter,
    (by: LrSort.date, ascending: false),
    changes: ref.watch(lrChangesProvider).stream,
    also: first.also,
    matches: first.matches,
    size: 25,
    keepRows: true,
  );
  void ask() {
    final q = question();
    notifier.ask(q.filter, also: q.also, matches: q.matches);
  }

  ref.listen(accountsFilterProvider, (_, _) => ask());
  ref.listen(accountsSearchProvider, (_, _) => ask());
  ref.listen(accountsDateRangeProvider, (_, _) => ask());
  ref.listen(accountsRegionProvider, (_, _) => ask());
  return notifier;
});
