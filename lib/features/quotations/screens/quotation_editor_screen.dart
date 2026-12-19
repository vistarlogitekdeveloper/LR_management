import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/models/party.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../../masters/providers/master_providers.dart';
import '../../reports/services/export_service.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/quotation_models.dart';
import '../providers/quotation_providers.dart';
import '../widgets/quotation_pdf.dart';

/// Create or edit a quotation ([id] null = new). From / To and Vehicle Type
/// suggest values from the Routes and Vehicle Types masters, and accept any
/// text typed; Trips and Zone are free text ("As required").
class QuotationEditorScreen extends ConsumerStatefulWidget {
  final String? id;
  const QuotationEditorScreen({super.key, this.id});

  @override
  ConsumerState<QuotationEditorScreen> createState() =>
      _QuotationEditorScreenState();
}

const zones = ['North', 'South', 'East', 'West', 'Central'];

/// 31 March closing the financial year of [d].
DateTime financialYearEnd(DateTime d) =>
    DateTime(d.month >= 4 ? d.year + 1 : d.year, 3, 31);

class _LineCtrls {
  final from = TextEditingController();
  final to = TextEditingController();
  final note = TextEditingController();
  final month = TextEditingController();
  final year = TextEditingController();
  final zone = TextEditingController();
  final vehicle = TextEditingController();
  final rate = TextEditingController();

  _LineCtrls([QuotationLine? l]) {
    if (l == null) return;
    from.text = l.fromCity;
    to.text = l.toCity;
    note.text = l.routeNote;
    month.text = l.tripsPerMonth;
    year.text = l.tripsPerYear;
    zone.text = l.zone;
    vehicle.text = l.vehicleType;
    rate.text = l.rate == 0 ? '' : l.rate.toStringAsFixed(0);
  }

  List<TextEditingController> get all => [
    from,
    to,
    note,
    month,
    year,
    zone,
    vehicle,
    rate,
  ];

  QuotationLine toLine() => QuotationLine(
    fromCity: from.text,
    toCity: to.text,
    routeNote: note.text,
    tripsPerMonth: month.text,
    tripsPerYear: year.text,
    zone: zone.text,
    vehicleType: vehicle.text,
    rate: double.tryParse(rate.text.replaceAll(',', '').trim()) ?? 0,
  );

  void dispose() {
    for (final c in all) {
      c.dispose();
    }
  }
}

class _QuotationEditorScreenState extends ConsumerState<QuotationEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _customer = TextEditingController();
  final _address = TextEditingController();
  final _contact = TextEditingController();
  final _subject = TextEditingController();
  final _terms = TextEditingController();
  final _signName = TextEditingController();
  final _signDesig = TextEditingController();
  final _lines = <_LineCtrls>[];
  String? _customerId;
  DateTime _date = DateTime.now();
  DateTime? _validUntil;
  Quotation? _saved;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(quotationRepositoryProvider);
    try {
      if (widget.id != null) {
        _fill(await repo.get(widget.id!));
      } else {
        final d = await repo.defaults();
        _subject.text = d.subject;
        _terms.text = d.terms;
        _validUntil = financialYearEnd(_date);
        _lines.add(_LineCtrls());
      }
    } catch (e) {
      _error = friendlyErrorMessage(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _fill(Quotation q) {
    _saved = q;
    _customerId = q.customerId;
    _customer.text = q.customerName;
    _address.text = q.customerAddress;
    _contact.text = q.contactPerson;
    _subject.text = q.subject;
    _terms.text = q.terms;
    _signName.text = q.signatoryName;
    _signDesig.text = q.signatoryDesignation;
    _date = q.date;
    _validUntil = q.validUntil;
    for (final l in _lines) {
      l.dispose();
    }
    _lines
      ..clear()
      ..addAll(q.lines.map(_LineCtrls.new));
    if (_lines.isEmpty) _lines.add(_LineCtrls());
  }

  @override
  void dispose() {
    for (final c in [
      _customer,
      _address,
      _contact,
      _subject,
      _terms,
      _signName,
      _signDesig,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Quotation _current() => Quotation(
    id: _saved?.id ?? '',
    number: _saved?.number ?? '',
    date: _date,
    validUntil: _validUntil,
    customerId: _customerId,
    customerName: _customer.text,
    customerAddress: _address.text,
    contactPerson: _contact.text,
    subject: _subject.text,
    terms: _terms.text,
    status: _saved?.status ?? QuotationStatus.draft,
    signatoryName: _signName.text,
    signatoryDesignation: _signDesig.text,
    lines: [for (final l in _lines) l.toLine()],
  );

  /// Saves; returns the saved quotation, or null when the form is not valid
  /// or the server refused it (a snackbar says why).
  Future<Quotation?> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return null;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(quotationRepositoryProvider);
      final q = _current();
      final saved = _saved == null
          ? await repo.create(q)
          : await repo.update(q);
      ref.invalidate(quotationListProvider);
      if (!mounted) return saved;
      setState(() => _fill(saved));
      messenger.showSnackBar(SnackBar(content: Text('Saved ${saved.number}')));
      if (widget.id == null) context.go('/quotations/${saved.id}');
      return saved;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save: ${friendlyErrorMessage(e)}')),
      );
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pdf() async {
    final saved = await _save();
    if (saved == null) return;
    final bytes = await buildQuotationPdf(saved);
    await ExportService.shareBytes(
      bytes,
      'Quotation_${saved.number.replaceAll('/', '-')}.pdf',
    );
  }

  Future<void> _setStatus(QuotationStatus s) async {
    final q = _saved;
    if (q == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ref
          .read(quotationRepositoryProvider)
          .setStatus(q.id, s);
      ref.invalidate(quotationListProvider);
      if (mounted) setState(() => _saved = updated);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> _pickDate({required bool valid}) async {
    final init = valid ? (_validUntil ?? financialYearEnd(_date)) : _date;
    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() => valid ? _validUntil = d : _date = d);
  }

  String? _required(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 700;
    final pad = mobile ? 14.0 : 28.0;
    final title = _saved == null ? 'New Quotation' : _saved!.number;
    return Scaffold(
      backgroundColor: AppColors.mist,
      body: Column(
        children: [
          AppTopbar(
            title: title,
            subtitle: _saved == null
                ? 'Transportation service quotation'
                : 'Status: ${_saved!.status.label}',
            actions: [
              AppButton(
                label: 'Back',
                icon: Icons.arrow_back_rounded,
                kind: BtnKind.ghost,
                small: true,
                onPressed: () => context.go('/quotations'),
              ),
              if (_saved != null)
                PopupMenuButton<QuotationStatus>(
                  tooltip: 'Change status',
                  onSelected: _setStatus,
                  itemBuilder: (_) => [
                    for (final s in QuotationStatus.values)
                      PopupMenuItem(value: s, child: Text('Mark ${s.label}')),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Chip(label: Text('Status')),
                  ),
                ),
              AppButton(
                label: 'Save',
                icon: Icons.save_outlined,
                kind: BtnKind.soft,
                small: true,
                loading: _busy,
                onPressed: _busy || _loading ? null : _save,
              ),
              AppButton(
                key: const ValueKey('quotation-pdf'),
                label: 'Save & PDF',
                icon: Icons.picture_as_pdf_outlined,
                small: true,
                onPressed: _busy || _loading ? null : _pdf,
              ),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : Form(
                    key: _formKey,
                    child: ListView(
                      padding: EdgeInsets.all(pad),
                      children: [
                        _details(mobile),
                        const SizedBox(height: 14),
                        _rates(mobile),
                        const SizedBox(height: 14),
                        _termsCard(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _grid(bool mobile, List<Widget> children) => Wrap(
    spacing: 14,
    runSpacing: 10,
    children: [
      for (final c in children)
        SizedBox(width: mobile ? double.infinity : 320, child: c),
    ],
  );

  Widget _details(bool mobile) {
    final customers = ref.watch(customerPartiesProvider);
    Party? picked;
    for (final p in customers) {
      if (p.id == _customerId) picked = p;
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Details',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 10),
          _grid(mobile, [
            LabeledField(
              label: 'Pick a customer (optional)',
              child: SearchableField<Party>(
                value: picked,
                options: customers,
                clearable: true,
                labelOf: (p) => p.name,
                subtitleOf: (p) => p.city,
                hintText: 'From Masters → Parties',
                dialogTitle: 'Select Customer',
                onChanged: (p) => setState(() {
                  _customerId = p?.id;
                  if (p != null) {
                    _customer.text = p.name;
                    _address.text = [
                      p.address,
                      p.city,
                    ].where((s) => s.trim().isNotEmpty).join(', ');
                    if (p.contact.trim().isNotEmpty) _contact.text = p.contact;
                  }
                }),
              ),
            ),
            LabeledField(
              label: 'Customer Name',
              required: true,
              child: TextFormField(controller: _customer, validator: _required),
            ),
            LabeledField(
              label: 'Customer Address',
              child: TextFormField(controller: _address, maxLines: 2),
            ),
            LabeledField(
              label: 'Contact Person',
              child: TextFormField(
                controller: _contact,
                decoration: const InputDecoration(
                  hintText: 'Name / Designation',
                ),
              ),
            ),
            LabeledField(
              label: 'Quotation Date',
              required: true,
              child: _DateBox(
                date: _date,
                onTap: () => _pickDate(valid: false),
              ),
            ),
            LabeledField(
              label: 'Valid Until',
              child: _DateBox(
                date: _validUntil,
                onTap: () => _pickDate(valid: true),
              ),
            ),
            LabeledField(
              label: 'Subject',
              child: TextFormField(controller: _subject),
            ),
            LabeledField(
              label: 'Signatory Name',
              child: TextFormField(controller: _signName),
            ),
            LabeledField(
              label: 'Signatory Designation',
              child: TextFormField(controller: _signDesig),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _rates(bool mobile) {
    final routes = ref.watch(routesProvider);
    final cities = <String>{
      for (final r in routes) ...[r.fromCity.trim(), r.toCity.trim()],
    }.where((c) => c.isNotEmpty).toList()..sort();
    final types = lookupList(
      ref.watch(lookupsMapProvider),
      'VEHICLE_TYPE',
    ).map((v) => v.label).toList();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Vehicle-wise and route-wise rates',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              AppButton(
                key: const ValueKey('quotation-add-row'),
                label: 'Add row',
                icon: Icons.add_rounded,
                kind: BtnKind.soft,
                small: true,
                onPressed: () => setState(() => _lines.add(_LineCtrls())),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < _lines.length; i++) ...[
            if (i > 0) const Divider(height: 22),
            Row(
              children: [
                Text(
                  'Row ${i + 1}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.slate,
                  ),
                ),
                const Spacer(),
                if (_lines.length > 1)
                  IconButton(
                    tooltip: 'Remove row',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () =>
                        setState(() => _lines.removeAt(i).dispose()),
                  ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _box(
                  mobile,
                  180,
                  _Suggest(
                    label: 'From',
                    ctrl: _lines[i].from,
                    options: cities,
                    validator: _required,
                  ),
                ),
                _box(
                  mobile,
                  180,
                  _Suggest(
                    label: 'To / Destination',
                    ctrl: _lines[i].to,
                    options: cities,
                    validator: _required,
                  ),
                ),
                _box(
                  mobile,
                  170,
                  TextFormField(
                    controller: _lines[i].note,
                    decoration: const InputDecoration(labelText: 'Route note'),
                  ),
                ),
                _box(
                  mobile,
                  130,
                  TextFormField(
                    controller: _lines[i].month,
                    decoration: const InputDecoration(
                      labelText: 'Trips / Month',
                      hintText: '10 or As required',
                    ),
                  ),
                ),
                _box(
                  mobile,
                  130,
                  TextFormField(
                    controller: _lines[i].year,
                    decoration: const InputDecoration(
                      labelText: 'Trips / Year',
                    ),
                  ),
                ),
                _box(
                  mobile,
                  120,
                  _Suggest(label: 'Zone', ctrl: _lines[i].zone, options: zones),
                ),
                _box(
                  mobile,
                  220,
                  _Suggest(
                    label: 'Vehicle Type',
                    ctrl: _lines[i].vehicle,
                    options: types,
                  ),
                ),
                _box(
                  mobile,
                  130,
                  TextFormField(
                    controller: _lines[i].rate,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Rate (₹)'),
                    validator: (v) {
                      final n = double.tryParse(
                        (v ?? '').replaceAll(',', '').trim(),
                      );
                      return n == null || n < 0 ? 'Enter the rate' : null;
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _box(bool mobile, double w, Widget child) =>
      SizedBox(width: mobile ? double.infinity : w, child: child);

  Widget _termsCard() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Terms & Conditions',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        const SizedBox(height: 4),
        const Text(
          'One term per line; they print numbered. {valid_until} prints the Valid Until date.',
          style: TextStyle(fontSize: 12, color: AppColors.slate),
        ),
        const SizedBox(height: 8),
        TextFormField(controller: _terms, minLines: 6, maxLines: 16),
      ],
    ),
  );
}

class _DateBox extends StatelessWidget {
  final DateTime? date;
  final VoidCallback onTap;
  const _DateBox({required this.date, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: const InputDecoration(
        suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
      ),
      child: Text(date == null ? 'Pick a date' : quotationDate(date!)),
    ),
  );
}

/// A text field that suggests [options] as you type and keeps whatever is
/// typed (pick or type).
class _Suggest extends StatefulWidget {
  final String label;
  final TextEditingController ctrl;
  final List<String> options;
  final String? Function(String?)? validator;
  const _Suggest({
    required this.label,
    required this.ctrl,
    required this.options,
    this.validator,
  });

  @override
  State<_Suggest> createState() => _SuggestState();
}

class _SuggestState extends State<_Suggest> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
    textEditingController: widget.ctrl,
    focusNode: _focus,
    optionsBuilder: (v) {
      final q = v.text.trim().toLowerCase();
      if (q.isEmpty) return widget.options.take(20);
      return widget.options.where((o) => o.toLowerCase().contains(q)).take(20);
    },
    fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextFormField(
      controller: ctrl,
      focusNode: focus,
      validator: widget.validator,
      decoration: InputDecoration(labelText: widget.label),
      onFieldSubmitted: (_) => onSubmit(),
    ),
    optionsViewBuilder: (context, onSelected, options) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 280),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final o in options)
                ListTile(
                  dense: true,
                  title: Text(o),
                  onTap: () => onSelected(o),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
