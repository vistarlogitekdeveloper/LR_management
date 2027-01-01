import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../../shared/models/consignee.dart';
import '../../../shared/models/consignor.dart';
import '../../../shared/models/driver.dart';
import '../../../shared/models/party.dart';
import '../../../shared/models/route_master.dart';
import '../../../shared/models/transporter.dart';
import '../../../shared/models/vehicle.dart';
import '../data/consignees_repository.dart';
import '../data/consignors_repository.dart';
import '../data/parties_repository.dart';
import '../data/drivers_repository.dart';
import '../data/routes_repository.dart';
import '../data/transporters_repository.dart';
import '../data/vehicles_repository.dart';
import 'master_list_notifier.dart';

// All masters are API-backed. Each notifier exposes `List<T>` so existing
// screens keep working; state is empty until the first load resolves (see
// MasterListNotifier), and the CRUD methods are async — callers await them to
// surface errors.

class ConsignorsNotifier extends MasterListNotifier<Consignor> {
  ConsignorsNotifier(this._repo, [super.changes]);
  final ConsignorsRepository _repo;

  @override
  Future<List<Consignor>> fetch() => _repo.list();

  Future<void> add(Consignor c) async {
    final created = await change(() => _repo.create(c));
    show((rows) => [...rows, created]);
  }

  Future<void> update(Consignor c) async {
    final updated = await change(() => _repo.update(c));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class PartiesNotifier extends MasterListNotifier<Party> {
  PartiesNotifier(this._repo, [super.changes]);
  final PartiesRepository _repo;

  @override
  Future<List<Party>> fetch() => _repo.list();

  Future<Party> add(Party p) async {
    final created = await change(() => _repo.create(p));
    show((rows) => [...rows, created]);
    return created;
  }

  Future<Party> update(Party p) async {
    final updated = await change(() => _repo.update(p));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
    return updated;
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class ConsigneesNotifier extends MasterListNotifier<Consignee> {
  ConsigneesNotifier(this._repo, [super.changes]);
  final ConsigneesRepository _repo;

  @override
  Future<List<Consignee>> fetch() => _repo.list();

  Future<void> add(Consignee c) async {
    final created = await change(() => _repo.create(c));
    show((rows) => [...rows, created]);
  }

  Future<void> update(Consignee c) async {
    final updated = await change(() => _repo.update(c));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class VehiclesNotifier extends MasterListNotifier<Vehicle> {
  VehiclesNotifier(this._repo, [super.changes]);
  final VehiclesRepository _repo;

  @override
  Future<List<Vehicle>> fetch() => _repo.list();

  Future<Vehicle> add(Vehicle v) async {
    final created = await change(() => _repo.create(v));
    show((rows) => [...rows, created]);
    return created;
  }

  Future<void> update(Vehicle v) async {
    final updated = await change(() => _repo.update(v));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class TransportersNotifier extends MasterListNotifier<Transporter> {
  TransportersNotifier(this._repo, [super.changes]);
  final TransportersRepository _repo;

  @override
  Future<List<Transporter>> fetch() => _repo.list();

  Future<Transporter> add(Transporter t) async {
    final created = await change(() => _repo.create(t));
    show((rows) => [...rows, created]);
    return created;
  }

  Future<void> update(Transporter t) async {
    final updated = await change(() => _repo.update(t));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class DriversNotifier extends MasterListNotifier<Driver> {
  DriversNotifier(this._repo, [super.changes]);
  final DriversRepository _repo;

  @override
  Future<List<Driver>> fetch() => _repo.list();

  Future<Driver> add(Driver d) async {
    final created = await change(() => _repo.create(d));
    show((rows) => [...rows, created]);
    return created;
  }

  Future<void> update(Driver d) async {
    final updated = await change(() => _repo.update(d));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

class RoutesNotifier extends MasterListNotifier<RouteMaster> {
  RoutesNotifier(this._repo, [super.changes]);
  final RoutesRepository _repo;

  @override
  Future<List<RouteMaster>> fetch() => _repo.list();

  Future<RouteMaster> add(RouteMaster r) async {
    final created = await change(() => _repo.create(r));
    show((rows) => [...rows, created]);
    return created;
  }

  Future<void> update(RouteMaster r) async {
    final updated = await change(() => _repo.update(r));
    show((rows) => [for (final x in rows) x.id == updated.id ? updated : x]);
  }

  Future<void> remove(String id) async {
    await change(() => _repo.remove(id));
    show((rows) => rows.where((x) => x.id != id).toList());
  }
}

// ---- Repository providers ----
final consignorsRepositoryProvider = Provider<ConsignorsRepository>(
  (ref) => ConsignorsRepository(ref.watch(apiClientProvider)),
);
final partiesRepositoryProvider = Provider<PartiesRepository>(
  (ref) => PartiesRepository(ref.watch(apiClientProvider)),
);
final consigneesRepositoryProvider = Provider<ConsigneesRepository>(
  (ref) => ConsigneesRepository(ref.watch(apiClientProvider)),
);
final vehiclesRepositoryProvider = Provider<VehiclesRepository>(
  (ref) => VehiclesRepository(ref.watch(apiClientProvider)),
);
final transportersRepositoryProvider = Provider<TransportersRepository>(
  (ref) => TransportersRepository(ref.watch(apiClientProvider)),
);
final driversRepositoryProvider = Provider<DriversRepository>(
  (ref) => DriversRepository(ref.watch(apiClientProvider)),
);
final routesRepositoryProvider = Provider<RoutesRepository>(
  (ref) => RoutesRepository(ref.watch(apiClientProvider)),
);

// ---- State notifier providers ----
final consignorsProvider =
    StateNotifierProvider<ConsignorsNotifier, List<Consignor>>(
      (ref) => ConsignorsNotifier(
        ref.watch(consignorsRepositoryProvider),
        ref.watch(masterChangesProvider),
      ),
    );

final partiesProvider = StateNotifierProvider<PartiesNotifier, List<Party>>(
  (ref) => PartiesNotifier(
    ref.watch(partiesRepositoryProvider),
    ref.watch(masterChangesProvider),
  ),
);

// Role-filtered views of the single parties master — feed the LR form's
// Consignor / Consignee / Customer pickers so each shows only its tagged
// parties.
final consignorPartiesProvider = Provider<List<Party>>(
  (ref) => ref.watch(partiesProvider).where((p) => p.isConsignor).toList(),
);
final consigneePartiesProvider = Provider<List<Party>>(
  (ref) => ref.watch(partiesProvider).where((p) => p.isConsignee).toList(),
);
final customerPartiesProvider = Provider<List<Party>>(
  (ref) => ref.watch(partiesProvider).where((p) => p.isCustomer).toList(),
);

final consigneesProvider =
    StateNotifierProvider<ConsigneesNotifier, List<Consignee>>(
      (ref) => ConsigneesNotifier(
        ref.watch(consigneesRepositoryProvider),
        ref.watch(masterChangesProvider),
      ),
    );

final vehiclesProvider = StateNotifierProvider<VehiclesNotifier, List<Vehicle>>(
  (ref) => VehiclesNotifier(
    ref.watch(vehiclesRepositoryProvider),
    ref.watch(masterChangesProvider),
  ),
);

final transportersProvider =
    StateNotifierProvider<TransportersNotifier, List<Transporter>>(
      (ref) => TransportersNotifier(
        ref.watch(transportersRepositoryProvider),
        ref.watch(masterChangesProvider),
      ),
    );

final driversProvider = StateNotifierProvider<DriversNotifier, List<Driver>>(
  (ref) => DriversNotifier(
    ref.watch(driversRepositoryProvider),
    ref.watch(masterChangesProvider),
  ),
);

final routesProvider = StateNotifierProvider<RoutesNotifier, List<RouteMaster>>(
  (ref) => RoutesNotifier(
    ref.watch(routesRepositoryProvider),
    ref.watch(masterChangesProvider),
  ),
);

// ---- First-load flags ----
// Each is `true` until its master's initial fetch settles (cleared by the
// route's RefreshGate). A master screen shows a shimmer while its flag is true
// AND its list is still empty, so a pending fetch is no longer shown as "No
// records". They persist for the app's lifetime, so re-entering a page keeps
// showing the already-loaded rows instead of flashing a shimmer.
StateProvider<bool> _firstLoad() => StateProvider<bool>((ref) {
  ref.watch(masterChangesProvider); // another user's first load is a first load
  return true;
});

final consignorsLoadingProvider = _firstLoad();
final partiesLoadingProvider = _firstLoad();
final consigneesLoadingProvider = _firstLoad();
final vehiclesLoadingProvider = _firstLoad();
final transportersLoadingProvider = _firstLoad();
final driversLoadingProvider = _firstLoad();
final routesLoadingProvider = _firstLoad();
