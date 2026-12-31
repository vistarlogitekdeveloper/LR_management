import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../data/quotation_models.dart';
import '../data/quotation_repository.dart';

final quotationRepositoryProvider = Provider<QuotationRepository>(
  (ref) => QuotationRepository(ref.watch(apiClientProvider)),
);

/// Signatories to suggest on the form; loaded afresh each time it opens.
final quotationSignatoriesProvider =
    FutureProvider.autoDispose<List<Signatory>>(
      (ref) => ref.watch(quotationRepositoryProvider).signatories(),
    );

/// List filters: search text and status (null = all).
final quotationSearchProvider = StateProvider<String>((ref) => '');
final quotationStatusFilterProvider = StateProvider<QuotationStatus?>(
  (ref) => null,
);

/// True while 'Download Excel' is loading the quotations.
final quotationExportBusyProvider = StateProvider<bool>((ref) => false);

final quotationListProvider = FutureProvider.autoDispose<List<Quotation>>((
  ref,
) {
  return ref
      .watch(quotationRepositoryProvider)
      .list(
        q: ref.watch(quotationSearchProvider),
        status: ref.watch(quotationStatusFilterProvider),
      );
});
