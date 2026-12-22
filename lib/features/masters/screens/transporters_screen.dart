import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../shared/models/transporter.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/master_providers.dart';
import '../widgets/master_actions.dart';
import '../widgets/master_page.dart';
import '../widgets/transporter_form_dialog.dart';

class TransportersScreen extends ConsumerWidget {
  const TransportersScreen({super.key});

  Future<void> _openForm(BuildContext context, {Transporter? existing}) async {
    await TransporterFormDialog.show(context, existing: existing);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transporters = ref.watch(transportersProvider);
    final user = ref.watch(currentUserProvider);
    final canEdit = user?.canManageTransporters ?? false;
    // Deleting a transporter is restricted to SUPER ADMINS only (matches the
    // backend guard). Add/edit stay open to the manage permission.
    final canDelete = user?.isSuperAdmin ?? false;

    return MasterPage(
      onRefresh: () => ref.read(transportersProvider.notifier).refresh(),
      emptyNoun: 'transporters',
      loading: ref.watch(transportersLoadingProvider),
      title: 'Transporter Master',
      subtitle: '${transporters.length} transporter partners',
      icon: Icons.handshake_outlined,
      canEdit: canEdit,
      onAdd: canEdit ? () => _openForm(context) : null,
      onEdit: canEdit
          ? (id) {
              final t = transporters.firstWhere((x) => x.id == id);
              _openForm(context, existing: t);
            }
          : null,
      onDelete: canDelete
          ? (id) async {
              final ok = await MasterActions.confirmDelete(
                context: context,
                label: 'this transporter',
              );
              if (!ok) return;
              try {
                await ref.read(transportersProvider.notifier).remove(id);
              } catch (e) {
                if (context.mounted) MasterActions.showError(context, e);
              }
            }
          : null,
      // MasterPage zips columns[i] to cells[i] positionally — keep the two
      // lists index-aligned.
      columns: const [
        'Name',
        'PAN',
        'TDS Applicable',
        'Advance %',
        'Bank',
        'Cheque',
      ],
      rows: [
        for (final t in transporters)
          MasterRow(
            id: t.id,
            cells: [
              t.name,
              t.pan,
              t.tds,
              '${pctText(t.advancePercent)}%',
              t.bankName.isEmpty ? '—' : t.bankName,
              t.hasDocument ? 'On file' : '—',
            ],
          ),
      ],
    );
  }
}
