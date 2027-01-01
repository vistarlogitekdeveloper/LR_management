import '../../../shared/widgets/section_title.dart';
import '../../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/models/party.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../../masters/providers/master_providers.dart';
import '../../reports/services/export_service.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/quotation_models.dart';
import '../data/quotation_validators.dart';
import '../providers/quotation_providers.dart';
import '../widgets/quotation_pdf.dart';
import '../widgets/quotation_result.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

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
  final halting = TextEditingController();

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
    halting.text = l.haltingCharge == null
        ? ''
        : l.haltingCharge!.toStringAsFixed(0);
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
    halting,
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
    haltingCharge: double.tryParse(halting.text.replaceAll(',', '').trim()),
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
  final _mobile = TextEditingController();
  final _subject = TextEditingController();
  final _terms = TextEditingController();
  final _signName = TextEditingController();
  final _signDesig = TextEditingController();
  final _signMobile = TextEditingController();
  final _email = TextEditingController();
  int _paymentDays = 30;
  final _lines = <_LineCtrls>[];
  String? _customerId;
  DateTime _date = DateTime.now();
  DateTime? _validUntil;
  Quotation? _saved;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  /// Set after the first Save that failed: fields then re-check as you type.
  bool _tried = false;
  String? _validUntilError;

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
    _mobile.text = q.contactMobile;
    _subject.text = q.subject;
    _terms.text = q.terms;
    _signName.text = q.signatoryName;
    _signDesig.text = q.signatoryDesignation;
    _signMobile.text = q.signatoryMobile;
    _email.text = q.customerEmail;
    _paymentDays = q.paymentDays;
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
      _mobile,
      _subject,
      _terms,
      _signName,
      _email,
      _signDesig,
      _signMobile,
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
    contactMobile: _mobile.text,
    subject: _subject.text,
    terms: _terms.text,
    status: _saved?.status ?? QuotationStatus.draft,
    signatoryName: _signName.text,
    signatoryDesignation: _signDesig.text,
    signatoryMobile: _signMobile.text,
    customerEmail: _email.text,
    paymentDays: _paymentDays,
    lines: [for (final l in _lines) l.toLine()],
  );

  /// Saves; returns the saved quotation, or null when the form is not valid
  /// or the server refused it (a snackbar says why).
  Future<Quotation?> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final formOk = _formKey.currentState?.validate() ?? false;
    final dateErr = validateValidUntil(_date, _validUntil);
    setState(() {
      _tried = true;
      _validUntilError = dateErr;
    });
    if (!formOk || dateErr != null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Please correct the fields marked in red.'),
        ),
      );
      return null;
    }
    setState(() => _busy = true);
    try {
      final repo = ref.read(quotationRepositoryProvider);
      final q = _current();
      final saved = _saved == null
          ? await repo.create(q)
          : await repo.update(q);
      ref.invalidate(quotationListProvider);
      ref.invalidate(quotationSignatoriesProvider);
      if (!mounted) return saved;
      setState(() => _fill(saved));
      messenger.showSnackBar(SnackBar(content: Text('Saved ${saved.number}')));
      if (widget.id == null) context.go('/quotations/${saved.id}');
      return saved;
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not save: ${friendlyErrorMessage(e)}'),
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

  /// "Email to customer": saves, builds the PDF and asks VTMS to mail it.
  Future<void> _sendEmail() async {
    final saved = await _save();
    if (saved == null || !mounted) return;
    final user = ref.read(currentUserProvider);
    final draft = await showAppDialog<_MailDraft>(
      context: context,
      builder: (_) => _SendDialog(
        initial: _MailDraft(
          to: saved.customerEmail,
          cc: '',
          subject: defaultMailSubject(saved),
          body: defaultMailBody(saved, senderName: user?.name ?? ''),
        ),
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pdf = await buildQuotationPdf(saved);
      final sent = await ref
          .read(quotationRepositoryProvider)
          .send(
            saved.id,
            to: splitEmails(draft.to),
            cc: splitEmails(draft.cc),
            subject: draft.subject,
            body: draft.body,
            pdf: pdf,
            filename: 'Quotation_${saved.number.replaceAll('/', '-')}.pdf',
          );
      ref.invalidate(quotationListProvider);
      if (!mounted) return;
      setState(() => _saved = sent);
      messenger.showSnackBar(
        SnackBar(content: Text('Quotation e-mailed to ${sent.sentTo}')),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not send: ${friendlyErrorMessage(e)}'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Send reminder": same addresses, same mail thread, the agreed wording
  /// (editable), the rates in the body and the PDF again.
  Future<void> _remind() async {
    final q = _saved;
    if (q == null || q.sentAt == null) return;
    String text = defaultReminderBody;
    try {
      final d = await ref.read(quotationRepositoryProvider).defaults();
      if (d.reminder.trim().isNotEmpty) text = d.reminder;
    } catch (_) {}
    if (!mounted) return;
    text = signedReminder(
      text,
      q,
      senderName: ref.read(currentUserProvider)?.name ?? '',
    );
    final body = await showAppDialog<String>(
      context: context,
      builder: (_) =>
          _ReminderDialog(to: q.sentTo, body: text, count: q.reminderCount),
    );
    if (body == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pdf = await buildQuotationPdf(q);
      final updated = await ref
          .read(quotationRepositoryProvider)
          .remind(
            q.id,
            body: body,
            pdf: pdf,
            filename: 'Quotation_${q.number.replaceAll('/', '-')}.pdf',
          );
      ref.invalidate(quotationListProvider);
      if (!mounted) return;
      setState(() => _saved = updated);
      messenger.showSnackBar(
        SnackBar(content: Text('Reminder sent to ${updated.sentTo}')),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not send: ${friendlyErrorMessage(e)}'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setStatus(QuotationStatus s) async {
    if (s.isResult) return _setResult(initial: s);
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
      messenger.showSnackBar(errorSnackBar(friendlyErrorMessage(e)));
    }
  }

  /// Won / No Result with a remark.
  Future<void> _setResult({QuotationStatus? initial}) async {
    final q = _saved;
    if (q == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showQuotationResultDialog(
      context,
      quotation: q,
      initial: initial,
    );
    if (choice == null || !mounted) return;
    try {
      final updated = await ref
          .read(quotationRepositoryProvider)
          .setResult(q.id, status: choice.status, remark: choice.remark);
      ref.invalidate(quotationListProvider);
      if (!mounted) return;
      setState(() => _saved = updated);
      messenger.showSnackBar(
        SnackBar(content: Text('Marked ${updated.status.label}')),
      );
    } catch (e) {
      messenger.showSnackBar(errorSnackBar(friendlyErrorMessage(e)));
    }
  }

  Future<void> _pickDate({required bool valid}) async {
    final init = valid ? (_validUntil ?? financialYearEnd(_date)) : _date;
    final d = await showDatePicker(
      context: context,
      initialDate: valid && init.isBefore(_date) ? _date : init,
      // Valid Until cannot be before the quotation date.
      firstDate: valid ? _date : DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() {
      valid ? _validUntil = d : _date = d;
      if (_tried) _validUntilError = validateValidUntil(_date, _validUntil);
    });
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 700;
    final pad = AppSpacing.page(context);
    final title = _saved == null ? 'New Quotation' : _saved!.number;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: title,
            subtitle: _saved == null
                ? 'Transportation service quotation'
                : sentLine(_saved!),
            actions: [
              AppButton(
                label: 'Back',
                icon: Icons.arrow_back_outlined,
                kind: BtnKind.ghost,
                small: true,
                onPressed: () => context.go('/quotations'),
              ),
              if (_saved != null)
                PopupMenuButton<QuotationStatus>(
                  key: const ValueKey('quotation-status-menu'),
                  tooltip: 'Status / result',
                  onSelected: _setStatus,
                  itemBuilder: (_) => [
                    for (final s in QuotationStatus.values)
                      PopupMenuItem(
                        value: s,
                        child: Text(
                          s.isResult ? 'Mark ${s.label}…' : 'Mark ${s.label}',
                        ),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Chip(
                      label: Text(_saved!.status.label),
                      labelStyle: TextStyle(
                        color: quotationStatusColor(_saved!.status),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
                kind: BtnKind.soft,
                small: true,
                onPressed: _busy || _loading ? null : _pdf,
              ),
              AppButton(
                key: const ValueKey('quotation-email'),
                label: 'Email to customer',
                icon: Icons.send_outlined,
                small: true,
                onPressed: _busy || _loading ? null : _sendEmail,
              ),
              if (_saved?.sentAt != null)
                AppButton(
                  key: const ValueKey('quotation-remind'),
                  label: 'Send reminder',
                  icon: Icons.notifications_active_outlined,
                  kind: BtnKind.soft,
                  small: true,
                  onPressed: _busy || _loading ? null : _remind,
                ),
            ],
          ),
          Expanded(
            child: _loading
                ? const PageSkeleton(shape: SkeletonShape.form)
                : _error != null
                ? Center(child: Text(_error!))
                : Form(
                    key: _formKey,
                    autovalidateMode: _tried
                        ? AutovalidateMode.onUserInteraction
                        : AutovalidateMode.disabled,
                    child: ListView(
                      padding: EdgeInsets.all(pad),
                      children: [
                        if (_saved != null) ...[
                          QuotationResultCard(
                            quotation: _saved!,
                            onChange: _busy ? null : () => _setResult(),
                          ),
                          const SizedBox(height: 16),
                        ],
                        _details(mobile),
                        const SizedBox(height: 16),
                        _rates(mobile),
                        const SizedBox(height: 16),
                        _termsCard(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// Equal columns across the whole card, as many as fit.
  Widget _grid(bool mobile, List<Widget> children) => LayoutBuilder(
    builder: (context, c) {
      const gap = AppSpacing.md;
      final cols = mobile ? 1 : (c.maxWidth / 280).floor().clamp(1, 4);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children)
            SizedBox(
              width: (c.maxWidth - gap * (cols - 1)) / cols,
              child: child,
            ),
        ],
      );
    },
  );

  Widget _details(bool mobile) {
    final customers = ref.watch(customerPartiesProvider);
    // Only suggestions: without them the fields are typed as before.
    final signatories =
        ref.watch(quotationSignatoriesProvider).valueOrNull ?? const [];
    Party? picked;
    for (final p in customers) {
      if (p.id == _customerId) picked = p;
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(
            icon: Icons.request_quote_outlined,
            title: 'Details',
          ),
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
                    if (p.mobile.trim().isNotEmpty) _mobile.text = p.mobile;
                  }
                }),
              ),
            ),
            LabeledField(
              label: 'Customer Name',
              required: true,
              child: TextFormField(
                controller: _customer,
                validator: validateCustomerName,
              ),
            ),
            LabeledField(
              label: 'Customer Address',
              required: true,
              child: TextFormField(
                controller: _address,
                maxLines: 2,
                validator: validateCustomerAddress,
              ),
            ),
            LabeledField(
              label: 'Contact Person',
              child: TextFormField(
                controller: _contact,
                validator: validateContactPerson,
                decoration: const InputDecoration(
                  hintText: 'Name / Designation',
                ),
              ),
            ),
            LabeledField(
              label: 'Contact Mobile',
              child: TextFormField(
                controller: _mobile,
                keyboardType: TextInputType.phone,
                maxLength: 40,
                decoration: const InputDecoration(
                  hintText: '98765 43210',
                  counterText: '',
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+()\-\s/,]')),
                ],
                validator: validateContactMobile,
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
              required: true,
              child: _DateBox(
                date: _validUntil,
                error: _validUntilError,
                onTap: () => _pickDate(valid: true),
              ),
            ),
            LabeledField(
              label: 'Subject',
              required: true,
              child: TextFormField(
                controller: _subject,
                validator: validateSubject,
              ),
            ),
            LabeledField(
              label: 'Signatory Name',
              required: true,
              child: _SignatoryField(
                ctrl: _signName,
                options: signatories,
                onPicked: (s) {
                  _signDesig.text = s.designation;
                  _signMobile.text = s.mobile;
                },
              ),
            ),
            LabeledField(
              label: 'Signatory Designation',
              required: true,
              child: TextFormField(
                key: const ValueKey('signatory-designation'),
                controller: _signDesig,
                validator: validateSignatoryDesignation,
              ),
            ),
            LabeledField(
              label: 'Signatory Contact No.',
              required: true,
              child: TextFormField(
                key: const ValueKey('signatory-mobile'),
                controller: _signMobile,
                keyboardType: TextInputType.phone,
                maxLength: 40,
                decoration: const InputDecoration(
                  hintText: '98765 43210',
                  counterText: '',
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+()\-\s/,]')),
                ],
                validator: validateSignatoryMobile,
              ),
            ),
            LabeledField(
              label: 'Customer Email',
              child: TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'buyer@customer.com, logistics@customer.com',
                ),
                validator: validateCustomerEmail,
              ),
            ),
            LabeledField(
              label: 'Payment Credit (term 8)',
              child: DropdownButtonFormField<int>(
                initialValue: _paymentDays,
                items: const [
                  DropdownMenuItem(value: 7, child: Text('7 days')),
                  DropdownMenuItem(value: 15, child: Text('15 days')),
                  DropdownMenuItem(value: 30, child: Text('30 days')),
                ],
                onChanged: (v) => setState(() => _paymentDays = v ?? 30),
              ),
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
          SectionTitle(
            icon: Icons.route_outlined,
            title: 'Vehicle-wise and route-wise rates',
            trailing: AppButton(
              key: const ValueKey('quotation-add-row'),
              label: 'Add row',
              icon: Icons.add_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: () => setState(() => _lines.add(_LineCtrls())),
            ),
          ),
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
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () =>
                        setState(() => _lines.removeAt(i).dispose()),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                _box(
                  mobile,
                  180,
                  _Suggest(
                    label: 'From *',
                    ctrl: _lines[i].from,
                    options: cities,
                    validator: (v) => validateCity(v, 'from city'),
                  ),
                ),
                _box(
                  mobile,
                  180,
                  _Suggest(
                    label: 'To / Destination *',
                    ctrl: _lines[i].to,
                    options: cities,
                    validator: (v) => validateCity(v, 'destination'),
                  ),
                ),
                _box(
                  mobile,
                  170,
                  TextFormField(
                    controller: _lines[i].note,
                    validator: validateRouteNote,
                    decoration: const InputDecoration(labelText: 'Route note'),
                  ),
                ),
                _box(
                  mobile,
                  130,
                  TextFormField(
                    controller: _lines[i].month,
                    validator: validateTrips,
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
                    validator: (v) =>
                        validateTripsYear(v, _lines[i].month.text),
                    decoration: const InputDecoration(
                      labelText: 'Trips / Year',
                    ),
                  ),
                ),
                _box(
                  mobile,
                  120,
                  _Suggest(
                    label: 'Zone',
                    ctrl: _lines[i].zone,
                    options: zones,
                    validator: validateZone,
                  ),
                ),
                _box(
                  mobile,
                  220,
                  _Suggest(
                    label: 'Vehicle Type *',
                    ctrl: _lines[i].vehicle,
                    options: types,
                    validator: (v) =>
                        validateVehicleType(v) ?? _duplicateRow(i),
                  ),
                ),
                _box(
                  mobile,
                  130,
                  TextFormField(
                    controller: _lines[i].rate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [_amountChars],
                    decoration: const InputDecoration(labelText: 'Rate (₹) *'),
                    validator: validateRate,
                  ),
                ),
                _box(
                  mobile,
                  150,
                  TextFormField(
                    controller: _lines[i].halting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [_amountChars],
                    validator: (v) => validateHalting(v, _lines[i].rate.text),
                    decoration: const InputDecoration(
                      labelText: 'Halting / day (₹)',
                      helperText: 'Term 7, after 24 h',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static final _amountChars = FilteringTextInputFormatter.allow(
    RegExp(r'[0-9.,]'),
  );

  /// "Same as row N" when an earlier row has this row's route and vehicle.
  String? _duplicateRow(int i) {
    final l = _lines[i];
    final key = rowKey(l.from.text, l.to.text, l.vehicle.text);
    for (var j = 0; j < i; j++) {
      final o = _lines[j];
      if (rowKey(o.from.text, o.to.text, o.vehicle.text) == key) {
        return 'Same route and vehicle as row ${j + 1}';
      }
    }
    return null;
  }

  Widget _box(bool mobile, double w, Widget child) =>
      SizedBox(width: mobile ? double.infinity : w, child: child);

  Widget _termsCard() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          icon: Icons.gavel_outlined,
          title: 'Terms & Conditions',
        ),
        const Text(
          'One term per line; they print numbered. {valid_until} prints the Valid Until date.',
          style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _terms,
          minLines: 6,
          maxLines: 16,
          validator: validateTerms,
        ),
      ],
    ),
  );
}

class _DateBox extends StatelessWidget {
  final DateTime? date;
  final VoidCallback onTap;
  final String? error;
  const _DateBox({required this.date, required this.onTap, this.error});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        suffixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
        errorText: error,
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

/// Signatory Name: suggests the signatories of earlier quotations; picking
/// one hands it to [onPicked], which fills the designation and contact no.
class _SignatoryField extends StatefulWidget {
  final TextEditingController ctrl;
  final List<Signatory> options;
  final ValueChanged<Signatory> onPicked;
  const _SignatoryField({
    required this.ctrl,
    required this.options,
    required this.onPicked,
  });

  @override
  State<_SignatoryField> createState() => _SignatoryFieldState();
}

class _SignatoryFieldState extends State<_SignatoryField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<Signatory>(
    textEditingController: widget.ctrl,
    focusNode: _focus,
    displayStringForOption: (s) => s.name,
    onSelected: widget.onPicked,
    optionsBuilder: (v) {
      final q = v.text.trim().toLowerCase();
      return widget.options
          .where((s) => s.name.toLowerCase().contains(q))
          .take(20);
    },
    // Enter does not pick: a new name typed in full must stay as typed.
    fieldViewBuilder: (context, ctrl, focus, _) => TextFormField(
      key: const ValueKey('signatory-name'),
      controller: ctrl,
      focusNode: focus,
      validator: validateSignatoryName,
    ),
    optionsViewBuilder: (context, onSelected, options) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 320),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final s in options)
                ListTile(
                  dense: true,
                  title: Text(s.name),
                  subtitle: s.detail.isEmpty ? null : Text(s.detail),
                  onTap: () => onSelected(s),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

String defaultMailSubject(Quotation q) =>
    'Quotation ${q.number} – Transportation Services – Vistar Logitek';

String defaultMailBody(Quotation q, {String senderName = ''}) {
  final name = q.contactPerson.trim().isEmpty
      ? "Sir / Ma'am"
      : q.contactPerson.split('/').first.trim();
  final valid = q.validUntil == null
      ? ''
      : ', valid until ${quotationDate(q.validUntil!)}';
  return 'Dear $name,\n\n'
      'Greetings from Vistar Logitek Private Limited.\n\n'
      'Thank you for your enquiry. Please find attached our quotation '
      '${q.number} dated ${quotationDate(q.date)} for transportation services$valid. '
      'The rates are given below.\n\n'
      'We request you to kindly review the rates and issue a Letter of Intent (LOI) '
      'or the Service Agreement at your earliest convenience, so that we can plan '
      'the vehicles and start the services.\n\n'
      'For any clarification, please reply to this e-mail.\n\n'
      '${mailSignature(q, senderName: senderName)}';
}

/// The sign-off of every quotation mail: the signatory's name, designation and
/// contact no. as on the PDF, then the company. A quotation without a signatory
/// is signed with the sender's name.
String mailSignature(Quotation q, {String senderName = ''}) {
  final signatory = q.signatoryName.trim();
  final designation = q.signatoryDesignation.trim();
  final mobile = q.signatoryMobile.trim();
  final lines = [
    'Warm regards,',
    if (signatory.isEmpty) senderName.trim() else ...[signatory, designation],
    'Vistar Logitek Private Limited',
    if (signatory.isNotEmpty && mobile.isNotEmpty) 'Contact No.: $mobile',
  ];
  return lines.where((l) => l.isNotEmpty).join('\n');
}

/// The reminder [text] signed like the quotation mail. Text that already
/// ends with a sign-off is left alone, so it is never signed twice.
String signedReminder(String text, Quotation q, {String senderName = ''}) {
  final t = text.trimRight();
  if (RegExp(
    r'^\s*(warm |kind |best )?regards\b',
    multiLine: true,
    caseSensitive: false,
  ).hasMatch(t)) {
    return t;
  }
  return '$t\n\n${mailSignature(q, senderName: senderName)}';
}

class _MailDraft {
  final String to;
  final String cc;
  final String subject;
  final String body;
  const _MailDraft({
    required this.to,
    required this.cc,
    required this.subject,
    required this.body,
  });
}

/// To / CC / subject / body before sending; the PDF is attached by VTMS.
class _SendDialog extends StatefulWidget {
  final _MailDraft initial;
  const _SendDialog({required this.initial});

  @override
  State<_SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<_SendDialog> {
  final _key = GlobalKey<FormState>();
  late final _to = TextEditingController(text: widget.initial.to);
  late final _cc = TextEditingController(text: widget.initial.cc);
  late final _subject = TextEditingController(text: widget.initial.subject);
  late final _body = TextEditingController(text: widget.initial.body);

  @override
  void dispose() {
    for (final c in [_to, _cc, _subject, _body]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _emails(String? v, {required bool required}) {
    final list = splitEmails(v ?? '');
    if (list.isEmpty) return required ? 'Enter the customer e-mail' : null;
    final bad = list.where((e) => !isEmail(e)).toList();
    return bad.isEmpty ? null : 'Not a valid e-mail: ${bad.first}';
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: const Text('Email quotation to customer'),
    content: SizedBox(
      width: 560,
      child: Form(
        key: _key,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const ValueKey('send-to'),
                controller: _to,
                decoration: const InputDecoration(labelText: 'To (customer)'),
                validator: (v) => _emails(v, required: true),
              ),
              TextFormField(
                controller: _cc,
                decoration: const InputDecoration(
                  labelText: 'CC (optional)',
                  helperText:
                      'You and the commercial desk are copied automatically; replies come to you.',
                ),
                validator: (v) => _emails(v, required: false),
              ),
              TextFormField(
                controller: _subject,
                decoration: const InputDecoration(labelText: 'Subject'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter a subject' : null,
              ),
              TextFormField(
                controller: _body,
                minLines: 8,
                maxLines: 16,
                decoration: const InputDecoration(labelText: 'Message'),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter the message' : null,
              ),
              const SizedBox(height: 8),
              const Row(
                children: [
                  Icon(Icons.attach_file_outlined, size: 16),
                  SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'The rates table is added to the message and the quotation PDF is attached.',
                    ),
                  ),
                ],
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
        key: const ValueKey('send-confirm'),
        icon: const Icon(Icons.send_outlined, size: 20),
        label: const Text('Send'),
        onPressed: () {
          if (!(_key.currentState?.validate() ?? false)) return;
          Navigator.pop(
            context,
            _MailDraft(
              to: _to.text,
              cc: _cc.text,
              subject: _subject.text.trim(),
              body: _body.text.trim(),
            ),
          );
        },
      ),
    ],
  );
}

/// "Status: Sent · e-mailed 21 Dec 2026 to … · 2 reminders (last 23 Dec 2026)"
String sentLine(Quotation q) {
  final parts = ['Status: ${q.status.label}'];
  if (q.sentAt != null) {
    parts.add('e-mailed ${quotationDate(q.sentAt!.toLocal())} to ${q.sentTo}');
  }
  if (q.reminderCount > 0) {
    final last = q.lastReminderAt == null
        ? ''
        : ' (last ${quotationDate(q.lastReminderAt!.toLocal())})';
    parts.add(
      '${q.reminderCount} reminder${q.reminderCount == 1 ? '' : 's'}$last',
    );
  }
  return parts.join(' · ');
}

/// The agreed reminder wording (also served by GET /quotations/defaults).
const defaultReminderBody =
    "Dear Sir/Ma'am,\n\nGreetings!\n\n"
    'As discussed, please find our most competitive transportation rates below for your review.\n\n'
    'Kindly review the rates and confirm your decision. If you have any concerns regarding the pricing, '
    'please let us know so we can discuss them.\n\n'
    'We look forward to your confirmation and the opportunity to work with you.\n\nThank you.';

class _ReminderDialog extends StatefulWidget {
  final String to;
  final String body;
  final int count;
  const _ReminderDialog({
    required this.to,
    required this.body,
    required this.count,
  });

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  late final _body = TextEditingController(text: widget.body);

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: const Text('Send reminder'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'To: ${widget.to}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Sent as a reply in the same e-mail thread, with the rates table in the '
              'message and the PDF attached.'
              '${widget.count > 0 ? ' Reminders sent so far: ${widget.count}.' : ''}',
              style: const TextStyle(
                fontSize: AppType.small,
                color: AppColors.slate,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('reminder-body'),
              controller: _body,
              minLines: 8,
              maxLines: 16,
              decoration: const InputDecoration(labelText: 'Message'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        key: const ValueKey('reminder-confirm'),
        icon: const Icon(Icons.send_outlined, size: 20),
        label: const Text('Send reminder'),
        onPressed: () {
          final t = _body.text.trim();
          if (t.isEmpty) return;
          Navigator.pop(context, t);
        },
      ),
    ],
  );
}
