import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../../shell/widgets/app_topbar.dart';
import '../../../core/utils/debouncer.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/table_scroll.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

class MasterRow {
  final String id;
  final List<String> cells;
  const MasterRow({required this.id, required this.cells});
}

/// [rows] ordered by column [col]: numbers as numbers, text ignoring case;
/// ties keep the original order.
List<MasterRow> sortMasterRows(List<MasterRow> rows, int col, bool ascending) {
  String at(MasterRow r) => col < r.cells.length ? r.cells[col].trim() : '';
  num? asNum(String v) => num.tryParse(v.replaceAll(',', ''));
  int compare(MasterRow a, MasterRow b) {
    final x = at(a), y = at(b);
    final nx = asNum(x), ny = asNum(y);
    if (nx != null && ny != null) return nx.compareTo(ny);
    // Blanks last, whichever way.
    if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
    return x.toLowerCase().compareTo(y.toLowerCase());
  }

  final indexed = [for (var i = 0; i < rows.length; i++) (i, rows[i])];
  indexed.sort((p, q) {
    var c = compare(p.$2, q.$2);
    final blank = at(p.$2).isEmpty || at(q.$2).isEmpty;
    if (!ascending && !blank) c = -c;
    return c != 0 ? c : p.$1.compareTo(q.$1);
  });
  return [for (final e in indexed) e.$2];
}

class MasterPage extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> columns;
  final List<MasterRow> rows;
  final bool canEdit;
  final VoidCallback? onAdd;
  final void Function(String id)? onEdit;
  final void Function(String id)? onDelete;

  /// True while the first fetch is in flight. When set and there are no rows
  /// yet, a shimmer is shown instead of the "No records" empty state, so a
  /// pending API call no longer looks like an empty master.
  final bool loading;

  /// Pull down to reload (phones), when the master can reload.
  final Future<void> Function()? onRefresh;

  /// What the rows are, for "No … yet"; defaults to the title.
  final String? emptyNoun;

  const MasterPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.columns,
    required this.rows,
    this.canEdit = false,
    this.onAdd,
    this.onEdit,
    this.onDelete,
    this.loading = false,
    this.onRefresh,
    this.emptyNoun,
  });

  @override
  State<MasterPage> createState() => _MasterPageState();
}

class _MasterPageState extends State<MasterPage> {
  String _query = '';
  final _searchDebounce = Debouncer();

  /// Header sort; null keeps the server's order.
  int? _sortCol;
  bool _ascending = true;

  @override
  void dispose() {
    _searchDebounce.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _query.isEmpty
        ? widget.rows
        : widget.rows.where((r) {
            final hay = r.cells.join(' ').toLowerCase();
            return hay.contains(_query.toLowerCase());
          }).toList();
    final sortCol = _sortCol;
    final ordered = sortCol == null
        ? filtered
        : sortMasterRows(filtered, sortCol, _ascending);

    final isMobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final pad = AppSpacing.page(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: widget.title,
            subtitle: widget.subtitle,
            actions: [
              if (widget.canEdit && widget.onAdd != null)
                AppButton(
                  label: 'Add new',
                  icon: Icons.add_outlined,
                  onPressed: widget.onAdd,
                ),
            ],
          ),
          Expanded(
            child: _pullToRefresh(
              SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.all(pad),
                child: AppCard(
                  panel: true,
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          // Search shrinks on mobile (capped on desktop) so it
                          // never collides with the count.
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 320,
                                ),
                                child: TextField(
                                  decoration: const InputDecoration(
                                    hintText: 'Search…',
                                    prefixIcon: Icon(
                                      Icons.search_outlined,
                                      color: AppColors.slate,
                                    ),
                                  ),
                                  onChanged: (v) => _searchDebounce(() {
                                    if (mounted) setState(() => _query = v);
                                  }),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Text(
                            widget.loading && widget.rows.isEmpty
                                ? 'Loading…'
                                : '${filtered.length} of ${widget.rows.length}',
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: AppType.small,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: isMobile ? 8 : 16),
                      LayoutBuilder(
                        builder: (context, c) {
                          // First load with nothing yet → shimmer, not "No
                          // records" (which would wrongly read as an empty master).
                          if (widget.rows.isEmpty && widget.loading) {
                            return const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: ShimmerRows(rows: 8),
                            );
                          }
                          if (filtered.isEmpty) {
                            final noun =
                                widget.emptyNoun ?? widget.title.toLowerCase();
                            return _query.isNotEmpty
                                ? EmptyState(
                                    compact: true,
                                    icon: Icons.search_off_outlined,
                                    title: 'No $noun match “$_query”',
                                    message:
                                        'Check the spelling, or search by '
                                        'another column.',
                                  )
                                : EmptyState(
                                    compact: true,
                                    icon: widget.icon,
                                    title: 'No $noun yet',
                                    message: widget.onAdd == null
                                        ? null
                                        : 'Add the first one, and it will be '
                                              'offered when you create an LR.',
                                    action: widget.onAdd == null
                                        ? null
                                        : AppButton(
                                            label: 'Add',
                                            icon: Icons.add_outlined,
                                            onPressed: widget.onAdd,
                                          ),
                                  );
                          }
                          // Phones: stacked cards. Wider: the data table.
                          return FadeIn(
                            child: c.maxWidth < 640
                                ? Column(
                                    children: [
                                      for (final row in ordered)
                                        _mobileCard(row),
                                    ],
                                  )
                                : TableScroll(child: _dataTable(ordered)),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileCard(MasterRow row) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Glass.tile,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Glass.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    row.cells.isNotEmpty ? row.cells.first : '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      fontSize: AppType.body,
                    ),
                  ),
                ),
              ),
              if (widget.canEdit) ...[
                if (widget.onEdit != null)
                  IconButton(
                    tooltip: 'Edit',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppColors.plum,
                      size: 20,
                    ),
                    onPressed: () => widget.onEdit!(row.id),
                  ),
                if (widget.onDelete != null)
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    icon: const Icon(
                      Icons.delete_outline,
                      color: AppColors.danger,
                      size: 20,
                    ),
                    onPressed: () => widget.onDelete!(row.id),
                  ),
              ],
            ],
          ),
          for (
            var i = 1;
            i < row.cells.length && i < widget.columns.length;
            i++
          )
            if (row.cells[i].trim().isNotEmpty && row.cells[i] != '—')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        widget.columns[i],
                        style: const TextStyle(
                          color: AppColors.slate,
                          fontSize: AppType.small,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        row.cells[i],
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: AppType.small,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _pullToRefresh(Widget scroll) {
    final onRefresh = widget.onRefresh;
    if (onRefresh == null) return scroll;
    return RefreshIndicator(
      color: AppColors.plum,
      onRefresh: onRefresh,
      child: scroll,
    );
  }

  Widget _dataTable(List<MasterRow> filtered) {
    return DataTable(
      sortColumnIndex: _sortCol,
      sortAscending: _ascending,
      headingRowColor: WidgetStatePropertyAll(
        AppColors.plum.withValues(alpha: 0.05),
      ),
      columnSpacing: 24,
      headingRowHeight: 44,
      dataRowMinHeight: 40,
      dataRowMaxHeight: 48,
      columns: [
        for (final (i, col) in widget.columns.indexed)
          DataColumn(
            columnWidth: flexColumn,
            onSort: (_, ascending) => setState(() {
              _sortCol = i;
              _ascending = ascending;
            }),
            label: Text(
              col,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                fontSize: AppType.small,
                letterSpacing: 0.3,
              ),
            ),
          ),
        if (widget.canEdit) const DataColumn(label: Text('')),
      ],
      rows: [
        for (final row in filtered)
          DataRow(
            cells: [
              for (final cell in row.cells) DataCell(Text(cell)),
              if (widget.canEdit)
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onEdit != null)
                        IconButton(
                          tooltip: 'Edit',
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: AppColors.plum,
                            size: 20,
                          ),
                          onPressed: () => widget.onEdit!(row.id),
                        ),
                      if (widget.onDelete != null)
                        IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(
                            Icons.delete_outline,
                            color: AppColors.danger,
                            size: 20,
                          ),
                          onPressed: () => widget.onDelete!(row.id),
                        ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
