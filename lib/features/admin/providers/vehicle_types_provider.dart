import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../../masters/providers/master_list_notifier.dart';
import '../data/vehicle_types_repository.dart';

final vehicleTypesRepositoryProvider = Provider<VehicleTypesRepository>(
  (ref) => VehicleTypesRepository(ref.watch(apiClientProvider)),
);

class VehicleTypesNotifier extends StateNotifier<List<VehicleTypeOption>> {
  VehicleTypesNotifier(this._repo, this._ref) : super(const []) {
    refresh();
  }
  final VehicleTypesRepository _repo;
  final Ref _ref;

  Future<void> refresh() async {
    try {
      state = await _repo.list();
    } catch (_) {
      // Keep prior state on a transient error; add/rename/remove surface theirs.
    }
  }

  // After a change, the Vehicle / Route forms' dropdowns re-read the types, and
  // so do the vehicle and route lists, whose rows carry the type's name.
  Future<void> _changed() async {
    _ref.read(masterChangesProvider).count++;
    _ref.invalidate(lookupsProvider);
    await refresh();
  }

  Future<void> add(String label) async {
    await _repo.create(label);
    await _changed();
  }

  Future<void> rename(String id, String label) async {
    await _repo.update(id, label);
    await _changed();
  }

  Future<void> remove(String id) async {
    await _repo.remove(id);
    await _changed();
  }
}

final vehicleTypesProvider =
    StateNotifierProvider<VehicleTypesNotifier, List<VehicleTypeOption>>(
      (ref) =>
          VehicleTypesNotifier(ref.watch(vehicleTypesRepositoryProvider), ref),
    );

/// First-load flag, cleared by the route's RefreshGate.
final vehicleTypesLoadingProvider = StateProvider<bool>((ref) => true);
