import '../../../shared/widgets/section_title.dart';
import '../../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../data/quotation_models.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// Won / No Result with a remark (22 Dec 2026): the dialog that sets it and
/// the card that shows the current result and its history.

Color quotationStatusColor(QuotationStatus s) => switch (s) {
  QuotationStatus.draft => AppColors.slate,
  QuotationStatus.sent => AppColors.orange,
  QuotationStatus.won => AppColors.ok,
  QuotationStatus.noResult => AppColors.danger,
};

/// "3 to 2000 characters", same as the server.
String? validateResultRemark(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Enter a remark';
  if (s.length < 3) return 'The remark is too short';
  if (s.length > 2000) return 'At most 2,000 characters';
  return null;
}

final _when = DateFormat('d MMM yyyy, h:mm a');

/// "by Shailesh Singh · 22 Dec 2026, 3:10 PM"
String resultByLine(String byName, DateTime? at) => [
  if (byName.trim().isNotEmpty) 'by ${byName.trim()}',
  if (at != null) _when.format(at.toLocal()),
].join(' · ');

typedef ResultChoice = ({QuotationStatus status, String remark});

/// Asks Won or No Result and a remark. [current] pre-selects the result
/// already set; [initial] pre-selects one (e.g. from a menu).
Future<ResultChoice?> showQuotationResultDialog(
  BuildContext context, {
  required Quotation quotation,
  QuotationStatus? initial,
}) => showAppDialog<ResultChoice>(
  context: context,
  builder: (_) => _ResultDialog(
    quotation: quotation,
    initial:
        initial ??
        (quotation.status.isResult ? quotation.status : QuotationStatus.won),
  ),
);

class _ResultDialog extends StatefulWidget {
  final Quotation quotation;
  final QuotationStatus initial;
  const _ResultDialog({required this.quotation, required this.initial});

  @override
  State<_ResultDialog> createState() => _ResultDialogState();
}

class _ResultDialogState extends State<_ResultDialog> {
  final _key = GlobalKey<FormState>();
  final _remark = TextEditingController();
  late QuotationStatus _status = widget.initial;

  @override
  void dispose() {
    _remark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quotation;
    return AppDialog(
      title: Text('Result of ${q.number}'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  q.customerName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (q.status.isResult) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Now: ${q.status.label} — ${q.resultRemark}',
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SegmentedButton<QuotationStatus>(
                  key: const ValueKey('result-choice'),
                  segments: const [
                    ButtonSegment(
                      value: QuotationStatus.won,
                      icon: Icon(Icons.emoji_events_outlined),
                      label: Text('Won'),
                    ),
                    ButtonSegment(
                      value: QuotationStatus.noResult,
                      icon: Icon(Icons.hourglass_disabled_outlined),
                      label: Text('No Result'),
                    ),
                  ],
                  selected: {_status},
                  onSelectionChanged: (s) => setState(() => _status = s.first),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('result-remark'),
                  controller: _remark,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    labelText: 'Remark *',
                    hintText: _status == QuotationStatus.won
                        ? 'e.g. PO received for 10 trips a month from Jan'
                        : 'e.g. Customer went with another transporter on price',
                  ),
                  validator: validateResultRemark,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const ValueKey('result-save'),
          icon: const Icon(Icons.check_outlined, size: 20),
          label: Text('Mark ${_status.label}'),
          onPressed: () {
            if (!(_key.currentState?.validate() ?? false)) return;
            Navigator.pop(context, (
              status: _status,
              remark: _remark.text.trim(),
            ));
          },
        ),
      ],
    );
  }
}

/// The current result and every earlier one, newest first.
class QuotationResultCard extends StatelessWidget {
  final Quotation quotation;
  final VoidCallback? onChange;
  const QuotationResultCard({
    super.key,
    required this.quotation,
    this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final q = quotation;
    final color = quotationStatusColor(q.status);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.emoji_events_outlined,
            title: 'Result',
            trailing: onChange == null
                ? null
                : TextButton.icon(
                    key: const ValueKey('result-change'),
                    onPressed: onChange,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: Text(q.status.isResult ? 'Change' : 'Mark result'),
                  ),
          ),
          if (!q.status.isResult)
            const Text(
              'Not decided yet. Mark Won or No Result with a remark once the '
              'customer replies.',
              style: TextStyle(color: AppColors.slate, fontSize: AppType.body),
            )
          else ...[
            Row(
              children: [
                Chip(
                  label: Text(q.status.label),
                  labelStyle: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    resultByLine(q.resultByName, q.resultAt),
                    style: const TextStyle(
                      color: AppColors.slate,
                      fontSize: AppType.small,
                    ),
                  ),
                ),
              ],
            ),
            Text(q.resultRemark),
          ],
          if (q.results.length > 1) ...[
            const Divider(height: 22),
            const Text(
              'History',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: AppType.body,
              ),
            ),
            const SizedBox(height: 8),
            for (final r in q.results)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 86,
                      child: Text(
                        r.status.label,
                        style: TextStyle(
                          color: quotationStatusColor(r.status),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.remark),
                          Text(
                            resultByLine(r.byName, r.at),
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: AppType.small,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
