import '../../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../masters/widgets/master_actions.dart';
import '../../masters/widgets/master_page.dart';
import '../providers/vehicle_types_provider.dart';
import '../../../core/theme/glass.dart';

/// Admin screen for the Vehicle Types used in Masters → Vehicles and on
/// routes. The organisation's own types can be added, renamed and removed
/// ("Remove" deactivates: vehicles that use it keep it). Built-in types
/// (Open Body, Closed Container, ...) are shared by every organisation and
/// are shown read-only.
class VehicleTypesScreen extends ConsumerWidget {
  const VehicleTypesScreen({super.key});

  static const builtIn = 'Built-in';

  Future<String?> _promptLabel(
    BuildContext context, {
    String initial = '',
  }) async {
    final ctrl = TextEditingController(text: initial);
    try {
      return await showAppDialog<String>(
        context: context,
        builder: (ctx) => AppDialog(
          title: Text(initial.isEmpty ? 'Add Vehicle Type' : 'Rename Type'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Vehicle type',
              hintText: 'e.g. 32 FT Container',
            ),
            onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Save'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  void _builtInNote(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Built-in types are shared by every organisation and cannot be '
          'changed here. Add a new type instead.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = ref.watch(vehicleTypesProvider);
    final n = ref.read(vehicleTypesProvider.notifier);
    final own = types.where((t) => !t.shared).length;

    return MasterPage(
      loading: ref.watch(vehicleTypesLoadingProvider),
      title: 'Vehicle Types',
      subtitle:
          '${types.length} types · $own added by you · used in Masters → '
          'Vehicles and Routes',
      icon: Icons.local_shipping_outlined,
      canEdit: true,
      onAdd: () async {
        final label = await _promptLabel(context);
        if (label == null || label.isEmpty) return;
        final dup = types.any(
          (t) => t.label.trim().toLowerCase() == label.toLowerCase(),
        );
        if (dup) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('"$label" already exists.')));
          }
          return;
        }
        try {
          await n.add(label);
        } catch (e) {
          if (context.mounted) MasterActions.showError(context, e);
        }
      },
      onEdit: (id) async {
        final current = types.firstWhere((t) => t.id == id);
        if (current.shared) return _builtInNote(context);
        final label = await _promptLabel(context, initial: current.label);
        if (label == null || label.isEmpty || label == current.label) return;
        try {
          await n.rename(id, label);
        } catch (e) {
          if (context.mounted) MasterActions.showError(context, e);
        }
      },
      onDelete: (id) async {
        final current = types.firstWhere((t) => t.id == id);
        if (current.shared) return _builtInNote(context);
        final ok = await MasterActions.confirmDelete(
          context: context,
          label: 'vehicle type "${current.label}"',
        );
        if (!ok) return;
        try {
          await n.remove(id);
        } catch (e) {
          if (context.mounted) MasterActions.showError(context, e);
        }
      },
      columns: const ['Vehicle Type', 'Code', 'Source'],
      rows: [
        for (final t in types)
          MasterRow(
            id: t.id,
            cells: [t.label, t.code, t.shared ? builtIn : 'Added by you'],
          ),
      ],
    );
  }
}
