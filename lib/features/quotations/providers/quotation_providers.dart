import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../data/quotation_models.dart';
import '../data/quotation_repository.dart';

final quotationRepositoryProvider = Provider<QuotationRepository>(
  (ref) => QuotationRepository(ref.watch(apiClientProvider)),
);

/// List filters: search text and status (null = all).
final quotationSearchProvider = StateProvider<String>((ref) => '');
final quotationStatusFilterProvider = StateProvider<QuotationStatus?>(
  (ref) => null,
);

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
