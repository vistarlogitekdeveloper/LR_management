import '../../../core/network/api_client.dart';

/// One Vehicle Type (VEHICLE_TYPE lookup value): the type picked on a vehicle
/// in Masters → Vehicles and on a route. [shared] marks a built-in type
/// (Open Body, Closed Container, ...) that every organisation uses: it is
/// listed but cannot be renamed or removed here.
class VehicleTypeOption {
  final String id;
  final String code;
  final String label;
  final bool shared;
  const VehicleTypeOption({
    required this.id,
    required this.code,
    required this.label,
    this.shared = false,
  });

  factory VehicleTypeOption.fromJson(Map<String, dynamic> j) =>
      VehicleTypeOption(
        id: j['id'] as String,
        code: (j['code'] as String?) ?? '',
        label: (j['label'] as String?) ?? '',
        shared: j['shared'] == true,
      );
}

class VehicleTypesRepository {
  VehicleTypesRepository(this._api);
  final ApiClient _api;
  static const _cat = 'VEHICLE_TYPE';

  Future<List<VehicleTypeOption>> list() async {
    final res = await _api.dio.get(
      '/lookups/manage/$_cat',
      queryParameters: {'include_shared': 'true'},
    );
    final rows = (res.data['data'] as List?) ?? const [];
    return rows
        .map(
          (e) => VehicleTypeOption.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();
  }

  Future<void> create(String label) async {
    await _api.dio.post('/lookups/manage/$_cat', data: {'label': label});
  }

  Future<void> update(String id, String label) async {
    await _api.dio.patch('/lookups/manage/options/$id', data: {'label': label});
  }

  Future<void> remove(String id) async {
    await _api.dio.delete('/lookups/manage/options/$id');
  }
}
