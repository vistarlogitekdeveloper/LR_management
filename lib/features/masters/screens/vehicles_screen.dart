import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/mock_data.dart';
import '../../../shared/models/driver.dart';
import '../../../shared/models/route_master.dart';
import '../../../shared/models/transporter.dart';
import '../../../shared/models/vehicle.dart';
import '../../../shared/widgets/form_field_spec.dart';
import '../../../shared/widgets/master_form_dialog.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lookups/data/lookup_value.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../providers/master_providers.dart';
import '../widgets/master_actions.dart';
import '../widgets/master_page.dart';

const _none = '(None)';

class VehiclesScreen extends ConsumerWidget {
  const VehiclesScreen({super.key});

  /// The field takes a bare number of tonnes, so render 12 rather than "12.0".
  static String _capacityText(double? mt) {
    if (mt == null || mt <= 0) return '';
    return mt.toStringAsFixed(mt.truncateToDouble() == mt ? 0 : 1);
  }

  static List<FormFieldSpec> _fields(
    Vehicle? v, {
    required List<String> vehicleTypes,
    required List<String> driverNames,
    required List<String> transporterNames,
    required List<String> routeNames,
  }) => [
    FormFieldSpec(
      name: 'number',
      label: 'Vehicle Number',
      required: true,
      uppercase: true,
      initialValue: v?.number,
    ),
    FormFieldSpec(
      name: 'type',
      label: 'Vehicle Type',
      type: FieldType.dropdown,
      required: true,
      options: vehicleTypes,
      initialValue: v?.type,
    ),
    FormFieldSpec(
      name: 'capacity',
      label: 'Capacity (MT)',
      type: FieldType.number,
      hint: 'e.g. 12',
      // Without this a value like "10MT" fails to parse and is silently
      // saved as no capacity at all — a 200 OK that quietly drops data.
      validator: (value) {
        final s = (value ?? '').trim();
        if (s.isEmpty) return null; // optional
        final n = double.tryParse(s);
        if (n == null) return 'Enter tonnes as a plain number, e.g. 12';
        if (n <= 0) return 'Must be greater than 0';
        return null;
      },
      initialValue: _capacityText(v?.capacityMt),
    ),
    FormFieldSpec(
      name: 'driver',
      label: 'Assigned Driver',
      type: FieldType.dropdown,
      options: [_none, ...driverNames],
      initialValue: (v != null && v.driver.isNotEmpty) ? v.driver : _none,
    ),
    FormFieldSpec(
      name: 'transporter',
      label: 'Transporter',
      type: FieldType.dropdown,
      options: [_none, ...transporterNames],
      initialValue: (v != null && v.transporterName.isNotEmpty)
          ? v.transporterName
          : _none,
    ),
    FormFieldSpec(
      name: 'route',
      label: 'Assigned Route',
      type: FieldType.dropdown,
      options: [_none, ...routeNames],
      initialValue: (v != null && v.routeName.isNotEmpty) ? v.routeName : _none,
    ),
  ];

  Future<void> _openForm(
    BuildContext context,
    WidgetRef ref, {
    Vehicle? existing,
    required List<LookupValue> vehicleTypes,
    required List<Driver> drivers,
    required List<Transporter> transporters,
    required List<RouteMaster> routes,
  }) async {
    final typeLabels = vehicleTypes.isEmpty
        ? MockData.vehicleTypes
        : vehicleTypes.map((e) => e.label).toList();
    final driverNames = drivers.map((d) => d.name).toList();
    final transporterNames = transporters.map((t) => t.name).toList();
    final routeNames = routes.map((r) => r.name).toList();

    await MasterFormDialog.show(
      context: context,
      title: existing == null ? 'New Vehicle' : 'Edit Vehicle',
      subtitle: 'Fleet master',
      fields: _fields(
        existing,
        vehicleTypes: typeLabels,
        driverNames: driverNames,
        transporterNames: transporterNames,
        routeNames: routeNames,
      ),
      initial: existing == null
          ? const {}
          : {
              'number': existing.number,
              'type': existing.type,
              'capacity': _capacityText(existing.capacityMt),
              'driver': existing.driver.isEmpty ? _none : existing.driver,
              'transporter': existing.transporterName.isEmpty
                  ? _none
                  : existing.transporterName,
              'route': existing.routeName.isEmpty ? _none : existing.routeName,
            },
      onSave: (values) async {
        try {
          final typeLabel = values['type'] ?? '';
          final typeId = vehicleTypes
              .where((e) => e.label == typeLabel)
              .map((e) => e.id)
              .cast<String?>()
              .firstWhere((_) => true, orElse: () => null);
          final driverName = values['driver'];
          final driver = (driverName == null || driverName == _none)
              ? null
              : drivers
                    .where((d) => d.name == driverName)
                    .cast<Driver?>()
                    .firstWhere((_) => true, orElse: () => null);
          final trName = values['transporter'];
          final transporter = (trName == null || trName == _none)
              ? null
              : transporters
                    .where((t) => t.name == trName)
                    .cast<Transporter?>()
                    .firstWhere((_) => true, orElse: () => null);
          final rName = values['route'];
          final route = (rName == null || rName == _none)
              ? null
              : routes
                    .where((r) => r.name == rName)
                    .cast<RouteMaster?>()
                    .firstWhere((_) => true, orElse: () => null);
          final capacity = double.tryParse(values['capacity'] ?? '') ?? 0;

          final n = ref.read(vehiclesProvider.notifier);
          if (existing == null) {
            await n.add(
              Vehicle(
                id: const Uuid().v4(),
                number: values['number'] ?? '',
                typeId: typeId ?? '',
                type: typeLabel,
                capacityMt: capacity,
                transporterId: transporter?.id,
                transporterName: transporter?.name ?? '',
                currentDriverId: driver?.id,
                driver: driver?.name ?? '',
                driverMobile: driver?.mobile ?? '',
                routeId: route?.id,
                routeName: route?.name ?? '',
              ),
            );
          } else {
            // Build explicitly (not copyWith) so picking "(None)" clears the FK.
            await n.update(
              Vehicle(
                id: existing.id,
                version: existing.version,
                number: values['number'] ?? existing.number,
                typeId: typeId ?? '',
                type: typeLabel,
                capacityMt: capacity,
                transporterId: transporter?.id,
                transporterName: transporter?.name ?? '',
                currentDriverId: driver?.id,
                driver: driver?.name ?? '',
                driverMobile: driver?.mobile ?? '',
                routeId: route?.id,
                routeName: route?.name ?? '',
              ),
            );
          }
          return true;
        } catch (e) {
          if (context.mounted) MasterActions.showError(context, e);
          return false;
        }
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicles = ref.watch(vehiclesProvider);
    final drivers = ref.watch(driversProvider);
    final transporters = ref.watch(transportersProvider);
    final routes = ref.watch(routesProvider);
    final vehicleTypes = lookupList(
      ref.watch(lookupsMapProvider),
      'VEHICLE_TYPE',
    );
    final user = ref.watch(currentUserProvider);
    final canEdit = user?.canManageVehicles ?? false;

    return MasterPage(
      onRefresh: () => ref.read(vehiclesProvider.notifier).refresh(),
      emptyNoun: 'vehicles',
      loading: ref.watch(vehiclesLoadingProvider),
      title: 'Vehicles & Drivers',
      subtitle: '${vehicles.length} vehicles in fleet',
      icon: Icons.local_shipping_outlined,
      canEdit: canEdit,
      onAdd: canEdit
          ? () => _openForm(
              context,
              ref,
              vehicleTypes: vehicleTypes,
              drivers: drivers,
              transporters: transporters,
              routes: routes,
            )
          : null,
      onEdit: canEdit
          ? (id) {
              final v = vehicles.firstWhere((x) => x.id == id);
              _openForm(
                context,
                ref,
                existing: v,
                vehicleTypes: vehicleTypes,
                drivers: drivers,
                transporters: transporters,
                routes: routes,
              );
            }
          : null,
      onDelete: canEdit
          ? (id) async {
              final ok = await MasterActions.confirmDelete(
                context: context,
                label: 'this vehicle',
              );
              if (!ok) return;
              try {
                await ref.read(vehiclesProvider.notifier).remove(id);
              } catch (e) {
                if (context.mounted) MasterActions.showError(context, e);
              }
            }
          : null,
      columns: const [
        'Vehicle No',
        'Type',
        'Capacity',
        'Driver',
        'Transporter',
        'Route',
      ],
      rows: [
        for (final v in vehicles)
          MasterRow(
            id: v.id,
            cells: [
              v.number,
              v.type,
              v.capacity,
              v.driver,
              v.transporterName,
              v.routeName,
            ],
          ),
      ],
    );
  }
}
