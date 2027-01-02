import '../../../shared/widgets/popup.dart';
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/file_opener.dart';
import '../../../core/utils/formatters.dart';
import '../data/lr_draft_store.dart';
import '../widgets/form_steps_bar.dart';
import '../../../core/utils/mime_types.dart';
import '../../../shared/models/attachment.dart';
import '../../../shared/models/driver.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/models/lr_template.dart';
import '../../../shared/models/part_description.dart';
import '../../../shared/models/party.dart';
import '../../../shared/models/route_master.dart';
import '../../../shared/models/transporter.dart';
import '../../../shared/models/vehicle.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/form_field_spec.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../../../shared/widgets/leave_guard.dart';
import '../../../shared/widgets/master_form_dialog.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../../shared/widgets/section_title.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lookups/data/lookup_value.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../../masters/providers/master_providers.dart';
import '../../users/basic_users_provider.dart';
import '../../masters/providers/part_descriptions_provider.dart';
import '../../masters/widgets/driver_form_dialog.dart';
import '../../masters/widgets/master_actions.dart';
import '../../masters/widgets/party_form_dialog.dart';
import '../../masters/widgets/route_form_dialog.dart';
import '../../masters/widgets/transporter_form_dialog.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/lr_repository.dart';
import '../providers/lr_providers.dart';
import '../providers/templates_provider.dart';
import '../utils/manual_lr_entry.dart';
import '../utils/shipping_no.dart';
import '../widgets/delivery_points_section.dart';
import '../widgets/lr_number_banner.dart';
import '../widgets/special_vehicle_toggle.dart';
import '../utils/lr_date_rules.dart';
import '../utils/lr_driver_rules.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/ewb_number.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

class CreateLrScreen extends ConsumerStatefulWidget {
  final String? editId;
  const CreateLrScreen({super.key, this.editId});

  @override
  ConsumerState<CreateLrScreen> createState() => _CreateLrScreenState();
}

/// One part/line within an invoice. Each maps to a backend invoice_item.
class _PartLineForm {
  final partDescription = TextEditingController();
  final nature = TextEditingController();
  final packages = TextEditingController(text: '0');
  final quantity = TextEditingController(text: '0');
  final weight = TextEditingController(text: '0');
  final chargeableWeight = TextEditingController(text: '0');
  final value = TextEditingController(text: '0');
  LookupValue? packageType;

  void dispose() {
    partDescription.dispose();
    nature.dispose();
    packages.dispose();
    quantity.dispose();
    weight.dispose();
    chargeableWeight.dispose();
    value.dispose();
  }
}

/// One invoice (number + optional ASN) that can carry many part lines.
class _InvoiceForm {
  final invoiceNo = TextEditingController();
  final asn = TextEditingController();
  final List<_PartLineForm> parts = [_PartLineForm()];

  void dispose() {
    invoiceNo.dispose();
    asn.dispose();
    for (final p in parts) {
      p.dispose();
    }
  }
}

/// One e-way bill row: the number, its load type and its last day.
class _EwbForm {
  _EwbForm({String number = '', this.loadTypeId, this.load, this.validUpto})
    : number = TextEditingController(text: number);

  final TextEditingController number;
  final focus = FocusNode();
  LookupValue? load;

  /// As saved: kept when the load type is no longer in the lookup list.
  String? loadTypeId;

  /// The last day as picked in this form. What a saved bill has already is not
  /// in here: see `_savedEwb`.
  DateTime? validUpto;

  bool get isBlank => number.text.trim().isEmpty;

  void dispose() {
    number.dispose();
    focus.dispose();
  }
}

class _CreateLrScreenState extends ConsumerState<CreateLrScreen> {
  final _formKey = GlobalKey<FormState>();

  // Anchors for scroll-to-first-missing-field on a failed save, one per
  // backend-mandatory selector (createLrSchema: consignor, consignee,
  // pay type, delivery type — lr_date defaults to today).
  final _consignorFieldKey = GlobalKey();
  final _consigneeFieldKey = GlobalKey();
  final _payTypeFieldKey = GlobalKey();
  final _deliveryTypeFieldKey = GlobalKey();
  final _customerFieldKey = GlobalKey();
  final _shippingNoFieldKey = GlobalKey();
  final _vehicleFieldKey = GlobalKey();
  final _driverFieldKey = GlobalKey();
  final _transporterFieldKey = GlobalKey();
  final _routeFieldKey = GlobalKey();
  final _freightFieldKey = GlobalKey();
  final _incentiveFieldKey = GlobalKey();

  // Per-field validation messages shown inline under each mandatory field;
  // set on a failed save, cleared as soon as the field is filled.
  final Map<String, String> _fieldErrors = {};

  Party? _consignor;
  Party? _customer;
  Party? _consignee;
  // Two-point delivery (migration 222): 1 = single point, the default.
  int _deliveryPoints = 1;
  // Special vehicle (migration 254): watched closely, halts alerted from 1 h.
  bool _special = false;
  Party? _secondConsignee;
  Vehicle? _vehicle;
  Transporter? _transporter;
  Driver? _driver;

  /// The driver the currently selected vehicle brought with it, so a later
  /// vehicle change can tell an auto-filled driver from a hand-picked one.
  String? _previousVehicleDriverId;
  RouteMaster? _route;

  LookupValue? _payType;
  LookupValue? _deliveryType;
  LookupValue? _capacity;
  LookupValue? _advancePaidBy;
  UserRef? _tripLeadUser;

  final _customerCtrl = TextEditingController();
  final _orderNoCtrl = TextEditingController();
  // Endurance only (utils/shipping_no.dart).
  final _shippingNoCtrl = TextEditingController();

  // Invoice & Goods: one or more invoices, each with one or more part lines.
  final List<_InvoiceForm> _invoices = [_InvoiceForm()];

  final _freightCtrl = TextEditingController(text: '0');
  final _doorCtrl = TextEditingController(text: '0');
  final _handlingCtrl = TextEditingController(text: '0');
  final _insuranceCtrl = TextEditingController(text: '0');
  final _additionalFreightCtrl = TextEditingController(text: '0');
  final _expressChargesCtrl = TextEditingController(text: '0');
  final _expressDriverCtrl = TextEditingController(text: '0');
  final _extraPointDeliveryCtrl = TextEditingController(text: '0');
  final _extraPointDriverCtrl = TextEditingController(text: '0');
  final _haltingChargeCtrl = TextEditingController(text: '0');
  final _detentionCtrl = TextEditingController(text: '0');
  final _advanceCtrl = TextEditingController(text: '0');
  // Share of the transporter freight released as this LR's advance. Seeded from
  // the selected transporter's default (see _selectTransporter) and editable
  // here for this one LR.
  final _advancePctCtrl = TextEditingController(
    text: pctText(kDefaultAdvancePercent),
  );
  final _mathadiCtrl = TextEditingController(text: '0');
  final _remarksCtrl = TextEditingController();
  // An LR may carry several e-way bills; always at least one (blank) row.
  final List<_EwbForm> _ewbs = [_EwbForm()];

  // LR date — null means "use the system date at save time".
  DateTime? _lrDate;
  DateTime? _inDateTime;
  DateTime? _outDateTime;

  bool _isEdit = false;
  bool _saving = false;
  bool _loading = true;
  LorryReceipt? _editing;

  // Stable per-form idempotency key: re-submitting the same new LR can never
  // create a duplicate (the server dedupes on this key).
  final String _idempotencyKey = const Uuid().v4();

  // A manual LR number the operator typed instead of the automatic one, with
  // its check (widgets/lr_number_banner.dart); null = the automatic number.
  ManualLrEntry? _manualNumber;
  // Bumped when the save finds the manual number already used, so the banner
  // checks it again and shows that.
  int _numberRecheck = 0;

  LrTemplate? _appliedTemplate;

  // ---- Steps bar -----------------------------------------------------------

  final _formScroll = ScrollController();
  final _stepKeys = List.generate(7, (_) => GlobalKey());
  int _currentStep = 0;

  /// An invisible mark at the top of section [i], for the steps bar.
  Widget _stepMarker(int i) => SizedBox(key: _stepKeys[i], height: 0);

  bool _anyError(List<String> keys) => keys.any(_fieldErrors.containsKey);

  List<FormStep> _steps() => [
    FormStep(
      'Customer',
      done: _customerCtrl.text.trim().isNotEmpty,
      hasError: _anyError(['customer', 'shippingNo']),
    ),
    FormStep(
      'Parties',
      done:
          _consignor != null &&
          _consignee != null &&
          (_deliveryPoints != 2 || _secondConsignee != null),
      hasError: _anyError(['consignor', 'consignee', 'secondConsignee']),
    ),
    FormStep(
      'Vehicle & Route',
      done:
          _vehicle != null &&
          _driver != null &&
          _transporter != null &&
          _route != null,
      hasError: _anyError([
        'vehicle',
        'driver',
        'transporter',
        'route',
        'deliveryType',
      ]),
    ),
    FormStep(
      'Invoice & Goods',
      done: _invoices.any((i) => i.invoiceNo.text.trim().isNotEmpty),
    ),
    FormStep('E-Way Bill', optional: true, done: _ewbs.any((e) => !e.isBlank)),
    FormStep(
      'Attachments',
      optional: true,
      done: _newFiles.isNotEmpty || _existingAttachments.isNotEmpty,
    ),
    FormStep(
      'Freight & Payment',
      done: _freightCtrl.text.trim().isNotEmpty && _payType != null,
      hasError: _anyError([
        'freight',
        'payType',
        'expressDriver',
        'extraPointDriver',
      ]),
    ),
  ];

  void _goToStep(int i) {
    final ctx = _stepKeys[i].currentContext;
    if (ctx == null) return;
    setState(() => _currentStep = i);
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
  }

  /// The section at the top of the form now: the last one whose mark has
  /// scrolled past a line a little below the top. Also refreshes the ticks,
  /// since the user is filling the form as they scroll.
  void _onFormScroll() {
    final viewport = _formScroll.position.context.storageContext
        .findRenderObject();
    if (viewport is! RenderBox) return;
    final top = viewport.localToGlobal(Offset.zero).dy + 120;
    var current = 0;
    for (var i = 0; i < _stepKeys.length; i++) {
      final box = _stepKeys[i].currentContext?.findRenderObject();
      if (box is RenderBox && box.localToGlobal(Offset.zero).dy <= top) {
        current = i;
      }
    }
    // At the very bottom the last short section can never reach the line.
    if (_formScroll.position.extentAfter < 4) current = _stepKeys.length - 1;
    if (current != _currentStep) setState(() => _currentStep = current);
  }

  // ---- Draft kept on this device (new LRs only) ---------------------------

  LrDraftStore? _draftStore;

  /// A draft found when the form opened, offered until restored or discarded.
  LrDraft? _offeredDraft;

  /// Waiting for the master lists before the draft goes into the form.
  bool _restoring = false;

  /// The manual number of the restored draft, for the number banner.
  String? _restoredManual;
  Timer? _draftTimer;
  String? _lastDraftFingerprint;

  Future<void> _offerDraft() async {
    final uid = ref.read(currentUserProvider)?.id;
    if (_isEdit || uid == null || uid.isEmpty) return;
    _draftStore = LrDraftStore(uid);
    final d = await _draftStore!.load();
    if (mounted && d != null) setState(() => _offeredDraft = d);
    _draftTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _keepDraft(),
    );
  }

  /// Saves the form as the draft when it changed; drops the draft when the
  /// form is back to how it started.
  void _keepDraft() {
    final store = _draftStore;
    if (store == null || _leaving || _baseline == null || !mounted) return;
    final fp = _fingerprint();
    if (fp == _lastDraftFingerprint) return;
    _lastDraftFingerprint = fp;
    if (fp == _baseline) {
      // Not while the draft is still on offer: that is the one in the store.
      if (_offeredDraft == null) store.clear();
    } else {
      store.save(
        LrDraft(
          savedAt: DateTime.now(),
          form: _formSnapshot(),
          lrDate: _lrDate,
        ),
      );
    }
  }

  Future<void> _restoreDraft() async {
    final d = _offeredDraft;
    if (d == null || _restoring) return;
    // What the form looked like before, so leaving afterwards still asks.
    _baseline ??= _fingerprint();
    setState(() => _restoring = true);
    final ready = await _listsFor(d.form);
    if (!mounted) return;
    setState(() => _restoring = false);
    // Without the lists it stays on offer; or it was discarded meanwhile.
    if (!ready || !identical(d, _offeredDraft)) return;
    final gone = _applySnapshot(d.form, draft: true);
    setState(() {
      if (d.lrDate != null) _lrDate = d.lrDate;
      _offeredDraft = null;
    });
    _showResult(
      gone.isEmpty
          ? 'Draft restored. Attachments are not kept in drafts.'
          : 'Draft restored. ${_goneText(gone)}',
      warning: gone.isNotEmpty,
    );
  }

  void _discardDraft() {
    setState(() => _offeredDraft = null);
    _draftStore?.clear();
  }

  String _goneText(List<String> gone) =>
      'No longer in the lists: ${gone.join(', ')}. Please choose again.';

  /// Waits for the lists that [snapshot] takes its rows from: it names them by
  /// id only, and a row that is not there yet would be lost. False, with a
  /// message, when they cannot be had.
  Future<bool> _listsFor(Map<String, dynamic> snapshot) async {
    bool names(String key) => '${snapshot[key] ?? ''}'.isNotEmpty;
    Future<bool> lookups() async {
      if (ref.read(lookupsProvider).hasError) ref.invalidate(lookupsProvider);
      try {
        await ref.read(lookupsProvider.future);
        return true;
      } catch (_) {
        return false;
      }
    }

    final lists = {
      if (names('consignor_id') ||
          names('consignee_id') ||
          names('second_consignee_id'))
        'parties': ref.read(partiesProvider.notifier).ready(),
      if (names('vehicle_id'))
        'vehicles': ref.read(vehiclesProvider.notifier).ready(),
      if (names('driver_id'))
        'drivers': ref.read(driversProvider.notifier).ready(),
      if (names('transporter_id'))
        'transporters': ref.read(transportersProvider.notifier).ready(),
      if (names('route_id'))
        'routes': ref.read(routesProvider.notifier).ready(),
      'pay and delivery types': lookups(),
    };
    final came = await Future.wait(lists.values);
    final missing = [
      for (final (i, name) in lists.keys.indexed)
        if (!came[i]) name,
    ];
    if (missing.isNotEmpty && mounted) {
      MasterActions.showError(
        context,
        'The list of ${missing.join(', ')} could not be loaded. Check the '
        'connection and try again.',
      );
    }
    return missing.isEmpty;
  }

  /// The form was saved or the user chose to leave: the draft is done with.
  void _dropDraft() {
    _draftTimer?.cancel();
    _draftStore?.clear();
  }

  List<Attachment> _existingAttachments = [];
  final List<PlatformFile> _newFiles = [];

  @override
  void initState() {
    super.initState();
    _isEdit = widget.editId != null;
    _formScroll.addListener(_onFormScroll);
    _leaveGuard = ref.read(leaveGuardProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _leaveGuard.state = _confirmLeave;
      _hydrate();
    });
  }

  // ---- Unsaved-changes guard ----------------------------------------------

  late final StateController<Future<bool> Function()?> _leaveGuard;

  /// The form as it was when the user first touched it (defaults and the
  /// LR being edited already filled in). Null until then, so a form that was
  /// only looked at never asks.
  String? _baseline;

  /// Set once the user has saved or agreed to leave, so the guard stays quiet.
  bool _leaving = false;

  String _fingerprint() {
    Object? payload;
    try {
      payload = _buildPayload(_lrDate ?? DateTime(2000));
    } catch (_) {
      payload = null;
    }
    return jsonEncode({
      'form': _formSnapshot(),
      'payload': payload,
      'date': _lrDate?.toIso8601String(),
      'files': _newFiles.length,
    }, toEncodable: (o) => o.toString());
  }

  bool get _dirty =>
      !_leaving && _baseline != null && _fingerprint() != _baseline;

  /// True when it is fine to leave: nothing changed, or the user said so.
  Future<bool> _confirmLeave() async {
    if (!mounted || !_dirty) return true;
    final leave = await confirmDiscard(context, what: 'LR');
    if (leave) {
      _leaving = true;
      _dropDraft();
    }
    return leave;
  }

  String get _cancelTarget => _isEdit ? '/lrs/${widget.editId}' : '/lrs';

  Future<void> _cancel() async {
    if (await _confirmLeave() && mounted) context.go(_cancelTarget);
  }

  Map<String, List<LookupValue>> get _lookups => ref.read(lookupsMapProvider);

  Future<void> _hydrate() async {
    // Pull the latest Part Descriptions master so the picker reflects edits
    // made elsewhere this session (e.g. an admin adding a new row).
    ref.read(partDescriptionsProvider.notifier).refresh();
    final parties = ref.read(partiesProvider);
    final customers = ref.read(customerPartiesProvider);
    final vehicles = ref.read(vehiclesProvider);
    final transporters = ref.read(transportersProvider);
    final drivers = ref.read(driversProvider);
    final routes = ref.read(routesProvider);

    if (_isEdit) {
      try {
        final lr = await ref.read(lrRepositoryProvider).getById(widget.editId!);
        _editing = lr;
        // Make sure the lookup catalog is loaded before resolving pay/delivery
        // type. On a cold-start (deep-link) edit the synchronous lookups map
        // can still be empty, which would otherwise leave these mandatory
        // fields blank and trip the validation on a perfectly valid LR.
        await ref.read(lookupsProvider.future);
        if (!mounted) return;
        T? pick<T>(List<T> list, bool Function(T) test) {
          for (final e in list) {
            if (test(e)) return e;
          }
          return null;
        }

        // Fall back to the LR's embedded party (cold-start edit before the
        // parties list has loaded) so Sender/Receiver never render blank.
        _consignor =
            pick(parties, (p) => p.id == lr.consignor.id) ??
            (lr.consignor.id.isNotEmpty
                ? Party(
                    id: lr.consignor.id,
                    name: lr.consignor.name,
                    gst: lr.consignor.gst,
                    city: lr.consignor.city,
                    address: lr.consignor.address,
                    contact: lr.consignor.contact,
                    mobile: lr.consignor.mobile,
                    email: lr.consignor.email,
                  )
                : null);
        _consignee =
            pick(parties, (p) => p.id == lr.consignee.id) ??
            (lr.consignee.id.isNotEmpty
                ? Party(
                    id: lr.consignee.id,
                    name: lr.consignee.name,
                    gst: lr.consignee.gst,
                    city: lr.consignee.location,
                    address: lr.consignee.address,
                    contact: lr.consignee.contact,
                    mobile: lr.consignee.mobile,
                    email: '',
                  )
                : null);
        _deliveryPoints = lr.isTwoPoint ? 2 : 1;
        final second = lr.secondConsignee;
        _secondConsignee = second == null || !lr.isTwoPoint
            ? null
            : pick(parties, (p) => p.id == second.id) ??
                  Party(
                    id: second.id,
                    name: second.name,
                    gst: second.gst,
                    city: lr.secondToCity.isNotEmpty
                        ? lr.secondToCity
                        : second.location,
                    address: second.address,
                    contact: second.contact,
                    mobile: second.mobile,
                    email: '',
                  );
        _vehicle =
            pick(vehicles, (v) => v.id == lr.vehicle.id) ??
            (lr.vehicle.id.isNotEmpty ? lr.vehicle : null);
        _previousVehicleDriverId = _vehicle?.currentDriverId;
        _transporter =
            pick(transporters, (t) => t.id == lr.transporter.id) ??
            (lr.transporter.id.isNotEmpty ? lr.transporter : null);
        // Same fallback as vehicle / transporter: the LR carries its own driver,
        // so a cold-start edit (the "Assign a driver" links land here) shows it
        // even before the drivers list has loaded, instead of a blank field the
        // now-mandatory check would then refuse.
        _driver =
            pick(drivers, (d) => d.id == lr.driverId) ??
            ((lr.driverId ?? '').isNotEmpty
                ? Driver(
                    id: lr.driverId!,
                    name: lr.driverName,
                    mobile: lr.driverMobile,
                    licenseNo: '',
                  )
                : null);
        // And the route, with its rates: after a reload the list is not there
        // yet, and an empty field would have to be filled in again.
        _route = pick(routes, (r) => r.id == lr.routeId) ?? lr.routeMaster;

        // Resolve by the real FK id first (most stable), then by code; never
        // fall back to an arbitrary lookup. If the saved value was
        // discontinued these stay null and the mandatory-field validation
        // flags them, so the user re-picks instead of silently persisting the
        // wrong pay/delivery type.
        _payType =
            lookupById(_lookups, 'PAY_TYPE', lr.payTypeId) ??
            lookupByCode(_lookups, 'PAY_TYPE', lr.payType.code);
        _deliveryType =
            lookupById(_lookups, 'DELIVERY_TYPE', lr.deliveryTypeId) ??
            lookupByCode(_lookups, 'DELIVERY_TYPE', lr.deliveryType.code);
        _capacity = lookupById(_lookups, 'VEHICLE_CAPACITY', lr.capacityId);
        _advancePaidBy = lookupById(
          _lookups,
          'ADVANCE_PAID_BY',
          lr.freight.advancePaidById,
        );
        _tripLeadUser = lr.freight.tripLeadUserId.isNotEmpty
            ? UserRef(
                id: lr.freight.tripLeadUserId,
                name: lr.freight.tripLeadUserName,
              )
            : null;
        _setEwbs([for (final e in lr.ewbs) (e.number, e.loadTypeId, null)]);

        _rebuildInvoicesFromItems(lr.items);

        _freightCtrl.text = lr.freight.freight.toStringAsFixed(0);
        _doorCtrl.text = lr.freight.doorDelivery.toStringAsFixed(0);
        _handlingCtrl.text = lr.freight.handling.toStringAsFixed(0);
        _insuranceCtrl.text = lr.freight.insurance.toStringAsFixed(0);
        _additionalFreightCtrl.text = lr.freight.additionalFreight
            .toStringAsFixed(0);
        _expressChargesCtrl.text = lr.freight.expressCharges.toStringAsFixed(0);
        _expressDriverCtrl.text = lr.freight.expressChargesDriverShare
            .toStringAsFixed(0);
        _extraPointDeliveryCtrl.text = lr.freight.extraPointDelivery
            .toStringAsFixed(0);
        _extraPointDriverCtrl.text = lr.freight.extraPointDeliveryDriverShare
            .toStringAsFixed(0);
        _haltingChargeCtrl.text = lr.freight.haltingCharge.toStringAsFixed(0);
        _detentionCtrl.text = lr.freight.detentionCharges.toStringAsFixed(0);
        _advanceCtrl.text = lr.freight.advance.toStringAsFixed(0);
        _advancePctCtrl.text = pctText(lr.freight.advancePercent);
        _mathadiCtrl.text = lr.freight.mathadi.toStringAsFixed(0);
        _remarksCtrl.text = lr.remarks ?? '';
        _special = lr.isSpecialVehicle;
        _customerCtrl.text = lr.customerName;
        _customer = _customerCtrl.text.trim().isEmpty
            ? null
            : pick(
                customers,
                (c) =>
                    c.name.trim().toLowerCase() ==
                    _customerCtrl.text.trim().toLowerCase(),
              );
        _orderNoCtrl.text = lr.orderNo;
        _shippingNoCtrl.text = lr.shippingNo;
        _lrDate = lr.date;
        _inDateTime = lr.inDateTime;
        _outDateTime = lr.outDateTime;
        _existingAttachments = List.of(lr.attachments);
      } catch (e) {
        if (mounted) MasterActions.showError(context, e);
      }
    } else {
      // New LR: start completely blank so the operator consciously picks each
      // value. (Use an LR Template at the top of the form to pre-fill defaults.)
      _consignor = null;
      _customer = null;
      _consignee = null;
      _vehicle = null;
      _transporter = null;
      _driver = null;
      _route = null;
      _payType = null;
      _deliveryType = null;
      _capacity = null;
      _advancePaidBy = null;
      _tripLeadUser = null;
    }
    if (mounted) setState(() => _loading = false);
    if (mounted) await _offerDraft();
  }

  @override
  void dispose() {
    _formScroll.dispose();
    _draftTimer?.cancel();
    // Catch the last few seconds of typing before the screen goes.
    if (!_leaving) {
      try {
        _keepDraft();
      } catch (_) {} // the 4-second save already has nearly all of it
    }
    final guard = _leaveGuard;
    final mine = _confirmLeave;
    // Not during the tree teardown itself: clear on the next microtask.
    Future.microtask(() {
      if (guard.state == mine) guard.state = null;
    });
    for (final c in [
      _customerCtrl,
      _orderNoCtrl,
      _shippingNoCtrl,
      _freightCtrl,
      _doorCtrl,
      _handlingCtrl,
      _insuranceCtrl,
      _additionalFreightCtrl,
      _expressChargesCtrl,
      _expressDriverCtrl,
      _extraPointDeliveryCtrl,
      _extraPointDriverCtrl,
      _haltingChargeCtrl,
      _detentionCtrl,
      _advanceCtrl,
      _advancePctCtrl,
      _mathadiCtrl,
      _remarksCtrl,
    ]) {
      c.dispose();
    }
    for (final inv in _invoices) {
      inv.dispose();
    }
    for (final e in _ewbs) {
      e.dispose();
    }
    super.dispose();
  }

  // Rebuild the invoice/part structure from an existing LR's items (edit mode),
  // grouping line items by (invoice_no + asn).
  void _rebuildInvoicesFromItems(List<InvoiceItem> items) {
    if (items.isEmpty) return; // keep the default empty invoice
    for (final inv in _invoices) {
      inv.dispose();
    }
    _invoices.clear();
    final byKey = <String, _InvoiceForm>{};
    final order = <String>[];
    for (final it in items) {
      final key = '${it.invoiceNo}${it.asn}';
      var f = byKey[key];
      if (f == null) {
        f = _InvoiceForm();
        for (final pp in f.parts) {
          pp.dispose();
        }
        f.parts.clear();
        f.invoiceNo.text = it.invoiceNo;
        f.asn.text = it.asn;
        byKey[key] = f;
        order.add(key);
      }
      final pl = _PartLineForm();
      pl.partDescription.text = it.partDescription;
      pl.nature.text = it.natureOfGoods;
      pl.packages.text = '${it.packages}';
      pl.quantity.text = '${it.quantity}';
      pl.weight.text = it.weight.toStringAsFixed(0);
      pl.chargeableWeight.text = it.chargeableWeight.toStringAsFixed(0);
      pl.value.text = it.grossValue.toStringAsFixed(0);
      pl.packageType = lookupById(_lookups, 'PACKAGE_TYPE', it.packageTypeId);
      f.parts.add(pl);
    }
    for (final key in order) {
      _invoices.add(byKey[key]!);
    }
  }

  // Rebuild the invoice/part structure from a saved template snapshot.
  void _applyInvoicesSnapshot(dynamic invList) {
    if (invList is! List || invList.isEmpty) return;
    for (final inv in _invoices) {
      inv.dispose();
    }
    _invoices.clear();
    for (final invMap in invList) {
      if (invMap is! Map) continue;
      final f = _InvoiceForm();
      for (final pp in f.parts) {
        pp.dispose();
      }
      f.parts.clear();
      f.invoiceNo.text = (invMap['invoice_no'] ?? '').toString();
      f.asn.text = (invMap['asn'] ?? '').toString();
      final parts = invMap['parts'];
      if (parts is List) {
        for (final pm in parts) {
          if (pm is! Map) continue;
          final pl = _PartLineForm();
          pl.partDescription.text = (pm['part_description'] ?? '').toString();
          pl.nature.text = (pm['nature_of_goods'] ?? '').toString();
          pl.packages.text = (pm['packages'] ?? '0').toString();
          pl.quantity.text = (pm['quantity'] ?? '0').toString();
          pl.weight.text = (pm['weight_kg'] ?? '0').toString();
          pl.chargeableWeight.text = (pm['chargeable_weight_kg'] ?? '0')
              .toString();
          pl.value.text = (pm['gross_value'] ?? '0').toString();
          pl.packageType = lookupById(
            _lookups,
            'PACKAGE_TYPE',
            pm['package_type_id'] as String?,
          );
          f.parts.add(pl);
        }
      }
      if (f.parts.isEmpty) f.parts.add(_PartLineForm());
      _invoices.add(f);
    }
    if (_invoices.isEmpty) _invoices.add(_InvoiceForm());
  }

  double _toDouble(TextEditingController c) =>
      double.tryParse(c.text.trim()) ?? 0;

  /// This LR's advance share. Blank means "use the transporter's default", and
  /// falls back to the standard 90 when no transporter is selected. Clamped to
  /// 0-100 so the value sent can never violate the backend CHECK constraint —
  /// a server-side rejection here would be especially costly, because the
  /// form's idempotency key is fixed for its lifetime and a rejected save makes
  /// every corrected retry fail with a 409.
  double get _advancePercentValue {
    final parsed = double.tryParse(_advancePctCtrl.text.trim());
    final v = parsed ?? _transporter?.advancePercent ?? kDefaultAdvancePercent;
    return v.clamp(0, 100).toDouble();
  }

  /// Mirrors the backend range so an out-of-range figure is caught inline
  /// rather than coming back as a 400 from the API.
  String? _validateAdvancePercent(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return null; // falls back to the transporter's default
    final n = double.tryParse(s);
    if (n == null) return 'Enter a plain number, e.g. 90';
    if (n < 0 || n > 100) return 'Must be between 0 and 100';
    return null;
  }

  /// What Accounts will actually release for the current freight + percentage —
  /// the same formula the backend applies on "Mark advance paid" (rounded to
  /// the nearest ₹1,000, clamped to the freight), shown live so the operator
  /// sees the real payout rather than just a percentage.
  double get _advancePreview {
    final freight = _toDouble(_freightCtrl);
    if (freight <= 0) return 0;
    final pct = _advancePercentValue;
    return (((freight * (pct / 100)) / 1000).roundToDouble() * 1000)
        .clamp(0, freight)
        .toDouble();
  }

  // Mirrors the backend-authoritative `total` so the preview matches what will
  // actually be saved: freight + charges + mathadi + the auto Vistar margin.
  // (gst & collection aren't editable on this form, so they are 0 for LRs
  // created here.) Client incentive charges (express / extra-point delivery)
  // are excluded — they are tracked separately below.
  double get _total =>
      _toDouble(_freightCtrl) +
      _toDouble(_doorCtrl) +
      _toDouble(_handlingCtrl) +
      _toDouble(_insuranceCtrl) +
      _toDouble(_mathadiCtrl) +
      _vistarMargin +
      _toDouble(_additionalFreightCtrl) +
      _toDouble(_haltingChargeCtrl) +
      _toDouble(_detentionCtrl);

  // ---- Client incentive charges split (live preview) -----------------------
  double get _expressVistarMargin {
    final m = _toDouble(_expressChargesCtrl) - _toDouble(_expressDriverCtrl);
    return m > 0 ? m : 0;
  }

  double get _extraPointVistarMargin {
    final m =
        _toDouble(_extraPointDeliveryCtrl) - _toDouble(_extraPointDriverCtrl);
    return m > 0 ? m : 0;
  }

  double get _driverIncentiveTotal =>
      _toDouble(_expressDriverCtrl) + _toDouble(_extraPointDriverCtrl);

  double get _incentiveVistarMargin =>
      _expressVistarMargin + _extraPointVistarMargin;

  double get _balance => _total - _toDouble(_advanceCtrl);

  // Visibility gates (migration 072): a user who cannot see transporter-side
  // amounts / the Vistar margin gets those inputs and preview rows hidden. Read
  // (not watched) — the signed-in user is stable for the life of this screen.
  bool get _canViewTransporterRate =>
      ref.read(currentUserProvider)?.canViewTransporterRate ?? false;
  bool get _canViewVistarMargin =>
      ref.read(currentUserProvider)?.canViewVistarMargin ?? false;
  // Migration 222: both granted by the super admin alone.
  bool get _canTwoPointDelivery =>
      ref.read(currentUserProvider)?.canTwoPointDelivery ?? false;
  bool get _canAddExtraCharges =>
      ref.read(currentUserProvider)?.canAddExtraCharges ?? false;

  // Master-manage permissions. They decide whether the Vehicle / Driver /
  // Transporter / Route pickers offer an "Add new …" entry, so an operator who
  // may only pick from the masters never sees a create path the backend would
  // refuse anyway.
  bool get _canManageVehicles =>
      ref.read(currentUserProvider)?.canManageVehicles ?? false;
  bool get _canManageDrivers =>
      ref.read(currentUserProvider)?.canManageDrivers ?? false;
  bool get _canManageTransporters =>
      ref.read(currentUserProvider)?.canManageTransporters ?? false;
  bool get _canManageRoutes =>
      ref.read(currentUserProvider)?.canManageRoutes ?? false;

  /// Auto-calculated Vistar margin = route customer rate − freight.
  /// (Zero when the selected route has no customer rate set.)
  double get _vistarMargin {
    final cr = _route?.customerRate ?? 0;
    if (cr <= 0) return 0;
    return cr - _toDouble(_freightCtrl);
  }

  Future<void> _pickInvoices() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const [
        'pdf',
        'jpg',
        'jpeg',
        'png',
        'webp',
        'heic',
        'xls',
        'xlsx',
        'doc',
        'docx',
        'csv',
      ],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    setState(() => _newFiles.addAll(picked.files));
  }

  Future<void> _removeExistingAttachment(Attachment a) async {
    try {
      await ref.read(lrRepositoryProvider).deleteAttachment(_editing!.id, a.id);
      setState(
        () => _existingAttachments = _existingAttachments
            .where((x) => x.id != a.id)
            .toList(),
      );
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    }
  }

  Future<void> _viewExisting(Attachment a) async {
    try {
      final bytes = await ref
          .read(lrRepositoryProvider)
          .downloadAttachmentBytes(_editing!.id, a.id);
      openFileInBrowser(bytes, a.mimeType ?? mimeForName(a.name), a.name);
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    }
  }

  void _viewPicked(PlatformFile f) {
    final bytes = f.bytes;
    if (bytes == null) return;
    try {
      openFileInBrowser(bytes, mimeForName(f.name), f.name);
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    }
  }

  String? _validateEwb(_EwbForm row) {
    final v = row.number.text.trim();
    // A row without a number is not saved: its date would be lost unnoticed.
    if (v.isEmpty) return row.validUpto == null ? null : 'Enter the number';
    final error = ewbNumberError(v);
    if (error != null) return error;
    if (_ewbs.where((e) => e.number.text.trim() == v).length > 1) {
      return 'This number is entered twice';
    }
    return null;
  }

  /// The bill of this row as the LR has it. By its number, so that the row
  /// stops showing its date once another number is typed.
  EwayBill? _savedEwb(_EwbForm row) {
    final number = row.number.text.trim();
    for (final e in _editing?.ewbs ?? const <EwayBill>[]) {
      if (e.number == number) return e;
    }
    return null;
  }

  Map<String, dynamic> _buildPayload(DateTime date) {
    return {
      // Set once, at creation (the server ignores it on an edit).
      if (!_isEdit && _manualNumber != null)
        'manual_number': _manualNumber!.number,
      'lr_date': date.toIso8601String().substring(0, 10),
      'customer_name': _customerCtrl.text.trim(),
      if (_orderNoCtrl.text.trim().isNotEmpty)
        'order_no': _orderNoCtrl.text.trim(),
      // Sent only for an Endurance customer; for anyone else the field is not
      // shown, and an edit that moves an LR off Endurance clears it.
      if (isEnduranceCustomer(_customerCtrl.text))
        'shipping_no': _shippingNoCtrl.text.trim()
      else if ((_editing?.shippingNo ?? '').isNotEmpty)
        'shipping_no': '',
      if (_inDateTime != null) 'in_datetime': _isoWall(_inDateTime!),
      if (_outDateTime != null) 'out_datetime': _isoWall(_outDateTime!),
      'consignor_id': _consignor!.id,
      'consignee_id': _consignee!.id,
      'delivery_points': _deliveryPoints,
      if (_deliveryPoints == 2 && _secondConsignee != null)
        'second_consignee_id': _secondConsignee!.id,
      if (_deliveryPoints == 2 && _secondConsignee != null)
        'second_to_city': _secondConsignee!.city,
      if (_vehicle != null) 'vehicle_id': _vehicle!.id,
      if (_transporter != null) 'transporter_id': _transporter!.id,
      if (_driver != null) 'driver_id': _driver!.id,
      if (_route != null) 'route_id': _route!.id,
      if (_route != null) 'from_city': _route!.fromCity,
      if (_route != null) 'to_city': _route!.toCity,
      'pay_type_id': _payType!.id,
      'delivery_type_id': _deliveryType!.id,
      if (_capacity != null) 'capacity_id': _capacity!.id,
      'freight': _toDouble(_freightCtrl),
      'door_delivery': _toDouble(_doorCtrl),
      'handling': _toDouble(_handlingCtrl),
      'insurance': _toDouble(_insuranceCtrl),
      'additional_freight': _toDouble(_additionalFreightCtrl),
      'express_charges': _toDouble(_expressChargesCtrl),
      'express_charges_driver_share': _toDouble(_expressDriverCtrl),
      'extra_point_delivery': _toDouble(_extraPointDeliveryCtrl),
      'extra_point_delivery_driver_share': _toDouble(_extraPointDriverCtrl),
      'halting_charge': _toDouble(_haltingChargeCtrl),
      'detention_charges': _toDouble(_detentionCtrl),
      'advance': _toDouble(_advanceCtrl),
      'advance_percent': _advancePercentValue,
      'mathadi': _toDouble(_mathadiCtrl),
      'vistar_margin': _vistarMargin,
      if (_advancePaidBy != null) 'advance_paid_by_id': _advancePaidBy!.id,
      if (_tripLeadUser != null) 'trip_lead_user_id': _tripLeadUser!.id,
      if (_remarksCtrl.text.trim().isNotEmpty)
        'remarks': _remarksCtrl.text.trim(),
      'is_special_vehicle': _special,
      'invoice_items': _buildInvoiceItems(date),
    };
  }

  // Flatten invoices → part lines into the backend invoice_items array. Each
  // part line becomes one item carrying its parent invoice's number/ASN.
  List<Map<String, dynamic>> _buildInvoiceItems(DateTime date) {
    final items = <Map<String, dynamic>>[];
    final isoDate = date.toIso8601String();
    int parseInt(String s) => int.tryParse(s.trim()) ?? 0;
    double parseDbl(String s) => double.tryParse(s.trim()) ?? 0;
    for (final inv in _invoices) {
      final invNo = inv.invoiceNo.text.trim();
      final asn = inv.asn.text.trim();
      for (final p in inv.parts) {
        final desc = p.partDescription.text.trim();
        final nature = p.nature.text.trim();
        final packages = parseInt(p.packages.text);
        final qty = parseInt(p.quantity.text);
        final weight = parseDbl(p.weight.text);
        final chargeable = parseDbl(p.chargeableWeight.text);
        final value = parseDbl(p.value.text);
        final hasData =
            invNo.isNotEmpty ||
            asn.isNotEmpty ||
            desc.isNotEmpty ||
            nature.isNotEmpty ||
            packages > 0 ||
            qty > 0 ||
            weight > 0 ||
            chargeable > 0 ||
            value > 0 ||
            p.packageType != null;
        if (!hasData) continue;
        items.add({
          if (invNo.isNotEmpty) 'invoice_no': invNo,
          'invoice_date': isoDate,
          if (asn.isNotEmpty) 'asn': asn,
          if (desc.isNotEmpty) 'part_description': desc,
          'quantity': qty,
          'weight_kg': weight,
          'chargeable_weight_kg': chargeable,
          'gross_value': value,
          'packages': packages,
          if (p.packageType != null) 'package_type_id': p.packageType!.id,
          if (nature.isNotEmpty) 'nature_of_goods': nature,
        });
      }
    }
    return items;
  }

  /// The e-way bills to save, or null when there is nothing to change.
  List<EwbInput>? _buildEwbs() {
    final ewbs = [
      for (final e in _ewbs)
        if (!e.isBlank)
          EwbInput(
            number: e.number.text.trim(),
            loadTypeId: e.load?.id ?? e.loadTypeId,
            validUpto: e.validUpto,
          ),
    ];
    return EwbInput.same(ewbs, _editing?.ewbs ?? const []) ? null : ewbs;
  }

  /// Puts [bills] (number, load type id, last day) in the form, replacing its
  /// rows.
  void _setEwbs(List<(String, String?, DateTime?)> bills) {
    for (final e in _ewbs) {
      e.dispose();
    }
    _ewbs.clear();
    for (final (number, loadId, validUpto)
        in bills.isEmpty ? [('', null, null)] : bills) {
      final id = (loadId ?? '').isEmpty ? null : loadId;
      _ewbs.add(
        _EwbForm(
          number: number,
          loadTypeId: id,
          load: lookupById(_lookups, 'EWB_LOAD_TYPE', id),
          validUpto: validUpto,
        ),
      );
    }
  }

  void _addEwb() {
    // Bills of one trip are usually the same load type.
    final last = _ewbs.last;
    final row = _EwbForm(load: last.load, loadTypeId: last.loadTypeId);
    setState(() => _ewbs.add(row));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ewbs.contains(row)) row.focus.requestFocus();
    });
  }

  void _removeEwb(_EwbForm row) {
    setState(() {
      _ewbs.remove(row);
      if (_ewbs.isEmpty) _ewbs.add(_EwbForm());
    });
    // Its text field is still on screen until this frame is drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  Future<void> _uploadNewFiles(String lrId) async {
    if (_newFiles.isEmpty) return;
    final repo = ref.read(lrRepositoryProvider);
    for (final f in _newFiles) {
      await repo.uploadAttachment(
        lrId,
        fileName: f.name,
        bytes: f.bytes,
        // On web `path` is unavailable (and throws); we always have bytes there.
        filePath: f.bytes == null ? f.path : null,
      );
    }
  }

  // ---- Templates -----------------------------------------------------------

  /// A full snapshot of the current form, stored as a template payload and as
  /// the draft. A field added to the form goes in here too, and into
  /// [_applySnapshot], or it is lost with the draft.
  Map<String, dynamic> _formSnapshot() => {
    'customer_name': _customerCtrl.text,
    'order_no': _orderNoCtrl.text,
    'consignor_id': _consignor?.id,
    'consignee_id': _consignee?.id,
    'vehicle_id': _vehicle?.id,
    'driver_id': _driver?.id,
    'transporter_id': _transporter?.id,
    'route_id': _route?.id,
    'pay_type_id': _payType?.id,
    'delivery_type_id': _deliveryType?.id,
    'capacity_id': _capacity?.id,
    'advance_paid_by_id': _advancePaidBy?.id,
    'trip_lead_user_id': _tripLeadUser?.id,
    'trip_lead_user_name': _tripLeadUser?.name,
    // The first bill also under the old keys, for older app versions.
    'ewb_load_type_id': _ewbs.first.load?.id,
    'ewb_number': _ewbs.first.number.text,
    'eway_bills': [
      for (final e in _ewbs)
        {
          'number': e.number.text,
          'load_type_id': e.load?.id ?? e.loadTypeId,
          'valid_upto': e.validUpto?.toIso8601String().substring(0, 10),
        },
    ],
    'invoices': [
      for (final inv in _invoices)
        {
          'invoice_no': inv.invoiceNo.text,
          'asn': inv.asn.text,
          'parts': [
            for (final p in inv.parts)
              {
                'part_description': p.partDescription.text,
                'nature_of_goods': p.nature.text,
                'packages': p.packages.text,
                'quantity': p.quantity.text,
                'weight_kg': p.weight.text,
                'chargeable_weight_kg': p.chargeableWeight.text,
                'gross_value': p.value.text,
                'package_type_id': p.packageType?.id,
              },
          ],
        },
    ],
    'freight': _freightCtrl.text,
    'door_delivery': _doorCtrl.text,
    'handling': _handlingCtrl.text,
    'insurance': _insuranceCtrl.text,
    'additional_freight': _additionalFreightCtrl.text,
    'express_charges': _expressChargesCtrl.text,
    'express_charges_driver_share': _expressDriverCtrl.text,
    'extra_point_delivery': _extraPointDeliveryCtrl.text,
    'extra_point_delivery_driver_share': _extraPointDriverCtrl.text,
    'halting_charge': _haltingChargeCtrl.text,
    'advance': _advanceCtrl.text,
    'advance_percent': _advancePctCtrl.text,
    'mathadi': _mathadiCtrl.text,
    'remarks': _remarksCtrl.text,
    'detention_charges': _detentionCtrl.text,
    'delivery_points': _deliveryPoints,
    'second_consignee_id': _secondConsignee?.id,
    'special_vehicle': _special,
    'shipping_no': _shippingNoCtrl.text,
    'vehicle_in': _inDateTime?.toIso8601String(),
    'vehicle_out': _outDateTime?.toIso8601String(),
    'manual_number': _isEdit ? null : _manualNumber?.number,
  };

  T? _byId<T>(List<T> list, dynamic id, String Function(T) idOf) {
    if (id == null) return null;
    for (final e in list) {
      if (idOf(e) == id) return e;
    }
    return null;
  }

  /// Match a customer master record by (case-insensitive) name — used to
  /// resolve the free-text customer_name back to a master row.
  Party? _byCustomerName(List<Party> list, String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final c in list) {
      if (c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  // ---- Vehicle selection / inline add --------------------------------------

  /// Selecting a vehicle auto-fills the driver + transporter it's linked to.
  /// (Call inside setState.)
  void _onVehicleSelected(Vehicle? v) {
    _vehicle = v;
    if (v == null) return;
    _fieldErrors.remove('vehicle');
    final drivers = ref.read(driversProvider);
    final transporters = ref.read(transportersProvider);
    final routes = ref.read(routesProvider);
    // Fill in the new vehicle's driver unless the user chose one by hand (see
    // driverAfterVehicleChange). _previousVehicleDriverId remembers which
    // driver the LAST vehicle brought, so an auto-filled one is still replaced.
    final vehicleDriver = (v.currentDriverId ?? '').isEmpty
        ? null
        : _byId(drivers, v.currentDriverId, (x) => x.id);
    _driver = driverAfterVehicleChange(
      current: _driver,
      previousVehicleDriverId: _previousVehicleDriverId,
      newVehicleDriver: vehicleDriver,
    );
    _previousVehicleDriverId = v.currentDriverId;
    if (_driver != null) _fieldErrors.remove('driver');
    if (v.transporterId != null && v.transporterId!.isNotEmpty) {
      final t = _byId(transporters, v.transporterId, (x) => x.id);
      // Carries the transporter's advance % too — same path as picking the
      // transporter by hand.
      if (t != null) _selectTransporter(t);
    }
    if (v.routeId != null && v.routeId!.isNotEmpty) {
      final r = _byId(routes, v.routeId, (x) => x.id);
      if (r != null) _selectRoute(r);
    }
  }

  /// Selecting a transporter carries that partner's agreed advance share onto
  /// this LR (the operator can still edit it for this one LR afterward), the
  /// same way selecting a route carries its base rate and capacity.
  ///
  /// Only a CHANGE of transporter re-seeds the percentage. Re-selecting the one
  /// already chosen leaves the field alone, so an operator's per-LR override
  /// isn't silently replaced by the master default. Loading an existing LR for
  /// edit (and restoring a draft/template) assigns `_transporter` directly
  /// rather than calling this, so a saved LR keeps the percentage it froze at
  /// creation even if the transporter's default has moved since.
  /// (Call inside setState.)
  void _selectTransporter(Transporter? t) {
    final previousId = _transporter?.id;
    _transporter = t;
    if (t == null) return;
    _fieldErrors.remove('transporter');
    if (t.id != previousId) {
      _advancePctCtrl.text = pctText(t.advancePercent);
    }
  }

  /// Selecting a route pre-fills Freight from the route's base rate (the
  /// operator can still edit it afterward). (Call inside setState.)
  void _selectRoute(RouteMaster? r) {
    _route = r;
    if (r == null) return;
    _fieldErrors.remove('route');
    if (r.baseRate > 0) {
      _freightCtrl.text = r.baseRate.toStringAsFixed(0);
      _fieldErrors.remove('freight');
    }
    // Vehicle capacity is a route attribute now — carry the route's capacity
    // onto the LR (this replaced the manual "Vehicle Capacity" field here).
    final capId = r.capacityId;
    _capacity = (capId != null && capId.isNotEmpty)
        ? LookupValue(
            id: capId,
            category: 'VEHICLE_CAPACITY',
            code: r.capacityCode ?? '',
            label: r.capacityLabel ?? '',
          )
        : null;
  }

  Future<void> _addCustomerInline() async {
    // Customers are parties tagged with the Customer role — create one with
    // that role pre-ticked and select it on this LR.
    final created = await PartyFormDialog.show(context, defaultCustomer: true);
    if (created == null || !mounted) return;
    setState(() {
      _customer = created;
      _customerCtrl.text = created.name;
      if (_customerCtrl.text.trim().isNotEmpty) _fieldErrors.remove('customer');
    });
  }

  /// Creates a vehicle without leaving the LR and selects it. Reached from the
  /// "Add Vehicle" button and from the vehicle picker's "Add new" entry, which
  /// passes whatever was typed in its search box as [prefillNumber].
  /// Returns the created vehicle (null if the form was dismissed).
  Future<Vehicle?> _addVehicleInline([String prefillNumber = '']) async {
    const none = '(None)';
    final vehicleTypes = lookupList(_lookups, 'VEHICLE_TYPE');
    final drivers = ref.read(driversProvider);
    final transporters = ref.read(transportersProvider);
    Vehicle? saved;

    await MasterFormDialog.show(
      context: context,
      title: 'New Vehicle',
      subtitle: 'Adds to your fleet and selects it on this LR',
      fields: [
        FormFieldSpec(
          name: 'number',
          label: 'Vehicle Number',
          required: true,
          uppercase: true,
          initialValue: prefillNumber.trim().toUpperCase(),
        ),
        FormFieldSpec(
          name: 'type',
          label: 'Vehicle Type',
          type: FieldType.dropdown,
          required: true,
          options: vehicleTypes.map((e) => e.label).toList(),
        ),
        const FormFieldSpec(
          name: 'capacity',
          label: 'Capacity (MT)',
          type: FieldType.number,
        ),
        FormFieldSpec(
          name: 'driver',
          label: 'Assigned Driver',
          type: FieldType.dropdown,
          options: [none, ...drivers.map((d) => d.name)],
          initialValue: none,
        ),
        FormFieldSpec(
          name: 'transporter',
          label: 'Transporter',
          type: FieldType.dropdown,
          options: [none, ...transporters.map((t) => t.name)],
          initialValue: none,
        ),
      ],
      onSave: (values) async {
        try {
          final typeLabel = values['type'] ?? '';
          final typeId = vehicleTypes
              .where((e) => e.label == typeLabel)
              .map((e) => e.id)
              .cast<String?>()
              .firstWhere((_) => true, orElse: () => null);
          final dName = values['driver'];
          final driver = (dName == null || dName == none)
              ? null
              : drivers
                    .where((d) => d.name == dName)
                    .cast<Driver?>()
                    .firstWhere((_) => true, orElse: () => null);
          final tName = values['transporter'];
          final transporter = (tName == null || tName == none)
              ? null
              : transporters
                    .where((t) => t.name == tName)
                    .cast<Transporter?>()
                    .firstWhere((_) => true, orElse: () => null);
          final created = await ref
              .read(vehiclesProvider.notifier)
              .add(
                Vehicle(
                  id: const Uuid().v4(),
                  number: values['number'] ?? '',
                  typeId: typeId ?? '',
                  type: typeLabel,
                  capacityMt: double.tryParse(values['capacity'] ?? '') ?? 0,
                  transporterId: transporter?.id,
                  transporterName: transporter?.name ?? '',
                  currentDriverId: driver?.id,
                  driver: driver?.name ?? '',
                  driverMobile: driver?.mobile ?? '',
                ),
              );
          // Re-fetch so the new vehicle carries its nested type/driver/transporter.
          await ref.read(vehiclesProvider.notifier).refresh();
          final full =
              _byId(ref.read(vehiclesProvider), created.id, (x) => x.id) ??
              created;
          saved = full;
          setState(() => _onVehicleSelected(full));
          return true;
        } catch (e) {
          if (mounted) MasterActions.showError(context, e);
          return false;
        }
      },
    );
    return saved;
  }

  /// Creates a driver from the driver picker's "Add new" entry, prefilled with
  /// whatever was typed in its search box, and returns it so the picker selects
  /// it. Uses the driver master's own dialog: a driver now carries an optional
  /// Aadhaar / PAN number and a scan of each, which the generic form cannot
  /// express, and going through the same dialog keeps the two entry points
  /// identical.
  Future<Driver?> _addDriverInline([String prefillName = '']) =>
      DriverFormDialog.show(context, initialName: prefillName.trim());

  /// Transporter and route creation reuse the masters' own dialogs — both carry
  /// more than the generic form can express (bank details + cheque upload; map
  /// pins for From/To), and both now hand the saved record back for selection.
  Future<Transporter?> _addTransporterInline([String prefillName = '']) =>
      TransporterFormDialog.show(context, initialName: prefillName.trim());

  Future<RouteMaster?> _addRouteInline() => RouteFormDialog.show(context);

  Future<void> _applyTemplate(LrTemplate t) async {
    setState(() => _appliedTemplate = t);
    final ready = await _listsFor(t.payload);
    // Another one was picked meanwhile, or the lists cannot be had.
    if (!mounted || !identical(t, _appliedTemplate)) return;
    if (!ready) return setState(() => _appliedTemplate = null);
    final gone = _applySnapshot(t.payload);
    _showResult(
      'Template "${t.title}" applied'
      '${gone.isEmpty ? '' : '. ${_goneText(gone)}'}',
      warning: gone.isNotEmpty,
    );
  }

  /// Fill the form from a snapshot (a template's payload or a saved draft), once
  /// [_listsFor] has its lists. Answers what those no longer have.
  ///
  /// Only a [draft] brings what belongs to one trip: the last day of its e-way
  /// bills, the vehicle's times, the shipping and the manual number.
  List<String> _applySnapshot(Map<String, dynamic> p, {bool draft = false}) {
    final parties = ref.read(partiesProvider);
    final vehicles = ref.read(vehiclesProvider);
    final transporters = ref.read(transportersProvider);
    final drivers = ref.read(driversProvider);
    final routes = ref.read(routesProvider);
    final lk = _lookups;
    String text(String key) => (p[key] ?? '').toString();
    final gone = <String>[];
    T? find<T>(String name, List<T> rows, String key, String Function(T) id) {
      final row = _byId(rows, p[key], id);
      if (row == null && text(key).isNotEmpty) gone.add(name);
      return row;
    }

    setState(() {
      _customerCtrl.text = text('customer_name');
      _orderNoCtrl.text = text('order_no');
      _consignor =
          find('consignor', parties, 'consignor_id', (c) => c.id) ?? _consignor;
      _consignee =
          find('consignee', parties, 'consignee_id', (c) => c.id) ?? _consignee;
      _vehicle = find('vehicle', vehicles, 'vehicle_id', (v) => v.id);
      _driver = find('driver', drivers, 'driver_id', (d) => d.id);
      _transporter = find(
        'transporter',
        transporters,
        'transporter_id',
        (t) => t.id,
      );
      _route = find('route', routes, 'route_id', (r) => r.id);
      if (draft) {
        _deliveryPoints = p['delivery_points'] == 2 ? 2 : 1;
        _secondConsignee = find(
          'second delivery point',
          parties,
          'second_consignee_id',
          (c) => c.id,
        );
        _special = p['special_vehicle'] == true;
        _shippingNoCtrl.text = text('shipping_no');
        _inDateTime = DateTime.tryParse(text('vehicle_in'));
        _outDateTime = DateTime.tryParse(text('vehicle_out'));
        // A draft from before January 2027 does not have it.
        if (text('detention_charges').isNotEmpty) {
          _detentionCtrl.text = text('detention_charges');
        }
        if (text('manual_number').isNotEmpty) {
          _restoredManual = text('manual_number');
        }
      }
      _payType =
          lookupById(lk, 'PAY_TYPE', p['pay_type_id'] as String?) ?? _payType;
      _deliveryType =
          lookupById(lk, 'DELIVERY_TYPE', p['delivery_type_id'] as String?) ??
          _deliveryType;
      _capacity =
          lookupById(lk, 'VEHICLE_CAPACITY', p['capacity_id'] as String?) ??
          _capacity;
      _advancePaidBy =
          lookupById(
            lk,
            'ADVANCE_PAID_BY',
            p['advance_paid_by_id'] as String?,
          ) ??
          _advancePaidBy;
      final tlUid = p['trip_lead_user_id'] as String?;
      if (tlUid != null && tlUid.isNotEmpty) {
        _tripLeadUser = UserRef(
          id: tlUid,
          name: (p['trip_lead_user_name'] as String?) ?? '',
        );
      }
      final bills = p['eway_bills'];
      _setEwbs([
        if (bills is List)
          for (final b in bills.whereType<Map>())
            (
              '${b['number'] ?? ''}',
              b['load_type_id'] as String?,
              draft ? DateTime.tryParse('${b['valid_upto']}') : null,
            )
        else
          (text('ewb_number'), p['ewb_load_type_id'] as String?, null),
      ]);
      _applyInvoicesSnapshot(p['invoices']);
      _freightCtrl.text = text('freight');
      _doorCtrl.text = text('door_delivery');
      _handlingCtrl.text = text('handling');
      _insuranceCtrl.text = text('insurance');
      _additionalFreightCtrl.text = text('additional_freight');
      _expressChargesCtrl.text = text('express_charges');
      _expressDriverCtrl.text = text('express_charges_driver_share');
      _extraPointDeliveryCtrl.text = text('extra_point_delivery');
      _extraPointDriverCtrl.text = text('extra_point_delivery_driver_share');
      _haltingChargeCtrl.text = text('halting_charge');
      _advanceCtrl.text = text('advance');
      // Older drafts/templates predate this field — fall back to the selected
      // transporter's default rather than restoring a blank.
      final draftPct = text('advance_percent');
      _advancePctCtrl.text = draftPct.isNotEmpty
          ? draftPct
          : pctText(_transporter?.advancePercent ?? kDefaultAdvancePercent);
      _mathadiCtrl.text = text('mathadi');
      _remarksCtrl.text = text('remarks');
    });
    return gone;
  }

  Future<void> _saveAsTemplate() async {
    final ctrl = TextEditingController(text: _appliedTemplate?.title ?? '');
    final title = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('Save as template'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Template title',
            hintText: 'e.g. Pune → Chakan · TBB',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (v.isNotEmpty) Navigator.pop(ctx, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title == null || !mounted) return;
    try {
      await ref.read(templatesProvider.notifier).create(title, _formSnapshot());
      _showResult('Template "$title" saved');
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    }
  }

  Future<void> _manageTemplates() async {
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (ctx, dialogRef, _) {
          final templates = dialogRef.watch(templatesProvider);
          return AppDialog(
            title: const Text('Manage templates'),
            content: SizedBox(
              width: 420,
              child: templates.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('No templates yet. Use “Save as template”.'),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final t in templates)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(t.title),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Rename',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 20,
                                  ),
                                  onPressed: () => _renameTemplate(t),
                                ),
                                IconButton(
                                  tooltip: 'Update with current form',
                                  icon: const Icon(
                                    Icons.sync_outlined,
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    try {
                                      await dialogRef
                                          .read(templatesProvider.notifier)
                                          .update(
                                            t.id,
                                            payload: _formSnapshot(),
                                          );
                                      _showResult(
                                        'Template "${t.title}" updated',
                                      );
                                    } catch (e) {
                                      if (mounted) {
                                        MasterActions.showError(context, e);
                                      }
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Delete',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 20,
                                    color: AppColors.danger,
                                  ),
                                  onPressed: () async {
                                    try {
                                      await dialogRef
                                          .read(templatesProvider.notifier)
                                          .remove(t.id);
                                    } catch (e) {
                                      if (mounted) {
                                        MasterActions.showError(context, e);
                                      }
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _renameTemplate(LrTemplate t) async {
    final ctrl = TextEditingController(text: t.title);
    final title = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('Rename template'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (v.isNotEmpty) Navigator.pop(ctx, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (title == null) return;
    try {
      await ref.read(templatesProvider.notifier).update(t.id, title: title);
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    }
  }

  void _showResult(String message, {bool warning = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: warning
              ? Colors.orange.shade800
              : Colors.green.shade700,
          duration: const Duration(seconds: 3),
          content: Row(
            children: [
              Icon(
                warning
                    ? Icons.warning_amber_outlined
                    : Icons.check_circle_outline,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
  }

  // Mandatory fields, in the order they appear on the form — drives both the
  // error message and which field is scrolled to.
  static const _mandatoryOrder = [
    'customer',
    'shippingNo',
    'consignor',
    'consignee',
    'vehicle',
    'driver',
    'transporter',
    'route',
    'deliveryType',
    'capacity',
    'freight',
    'payType',
  ];
  static const _mandatoryLabels = {
    'customer': 'Customer Name',
    'shippingNo': 'Shipping No',
    'consignor': 'Consignor / Sender',
    'consignee': 'Consignee / Receiver',
    'vehicle': 'Vehicle Number',
    'driver': 'Driver (with a 10-digit mobile)',
    'transporter': 'Transporter Name',
    'route': 'Route',
    'deliveryType': 'Delivery Type',
    'capacity': 'Vehicle Capacity',
    'freight': 'Freight',
    'payType': 'Pay Type',
  };

  /// Checks the backend-mandatory fields (createLrSchema: consignor, consignee,
  /// pay type, delivery type). On failure every missing field is flagged inline,
  /// an accurate message naming them is shown, and the form scrolls to the
  /// first one. Returns true only when the form is safe to submit.
  bool _validateMandatory() {
    final errors = <String, String>{};
    if (_customerCtrl.text.trim().isEmpty) {
      errors['customer'] = 'Enter a customer name.';
    }
    final shippingErr = shippingNoError(
      _customerCtrl.text,
      _shippingNoCtrl.text,
    );
    if (shippingErr != null) errors['shippingNo'] = shippingErr;
    if (_consignor == null) {
      errors['consignor'] = 'Select a consignor / sender.';
    }
    if (_consignee == null) {
      errors['consignee'] = 'Select a consignee / receiver.';
    }
    if (_deliveryPoints == 2 && _secondConsignee == null) {
      errors['secondConsignee'] =
          'Select the consignee for the second delivery point.';
    }
    if (_vehicle == null) {
      errors['vehicle'] = 'Select a vehicle.';
    }
    // Tracking starts when the LR is saved and follows the driver's mobile, so
    // the driver is required and must have a usable number (lrDriverError).
    final editingStatus = _editing?.status;
    final driverError = lrDriverError(
      driver: _driver,
      closed:
          editingStatus == LrStatus.delivered ||
          editingStatus == LrStatus.cancelled,
      savedDriverId: _editing?.driverId,
    );
    if (driverError != null) errors['driver'] = driverError;
    if (_transporter == null) {
      errors['transporter'] = 'Select a transporter.';
    }
    if (_route == null) {
      errors['route'] = 'Select a route.';
    }
    if (_deliveryType == null) {
      errors['deliveryType'] = 'Select a delivery type.';
    }
    // Only require freight from users who can see the transporter-side amount.
    // When the Freight input is hidden (no VIEW_TRANSPORTER_RATE) the backend
    // strips the field on save, so demanding it here would make save impossible
    // and scroll to a field that isn't rendered.
    if (_canViewTransporterRate && _toDouble(_freightCtrl) <= 0) {
      errors['freight'] = 'Enter the freight amount.';
    }
    if (_payType == null) {
      errors['payType'] = 'Select a pay type.';
    }
    // A client incentive's driver share can't exceed the amount the client
    // paid for that head (else Vistar's margin would go negative).
    if (_canViewTransporterRate &&
        _toDouble(_expressDriverCtrl) > _toDouble(_expressChargesCtrl)) {
      errors['expressDriver'] =
          "Driver's share can't exceed the express charges.";
    }
    if (_canViewTransporterRate &&
        _toDouble(_extraPointDriverCtrl) > _toDouble(_extraPointDeliveryCtrl)) {
      errors['extraPointDriver'] =
          "Driver's share can't exceed the extra point delivery amount.";
    }

    // Also run the text-field validators (EWB format, etc.).
    final textOk = _formKey.currentState?.validate() ?? true;

    if (errors.isEmpty && textOk) {
      if (_fieldErrors.isNotEmpty) setState(() => _fieldErrors.clear());
      return true;
    }

    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
    });

    if (errors.isNotEmpty) {
      final missing = _mandatoryOrder.where(errors.containsKey).toList();
      if (missing.isNotEmpty) {
        final names = missing.map((k) => _mandatoryLabels[k]).join(', ');
        MasterActions.showError(
          context,
          missing.length == 1
              ? '$names is required.'
              : 'Please fill the required field(s): $names.',
        );
        // Scroll once the inline messages have been laid out, so the target
        // settles at a stable position.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToField(missing.first);
        });
      } else {
        // Only non-mandatory value errors (e.g. an incentive driver share
        // entered above the client amount) — highlight and scroll to them.
        MasterActions.showError(
          context,
          'Please correct the highlighted fields.',
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToField(errors.keys.first);
        });
      }
    } else {
      MasterActions.showError(
        context,
        'Please correct the highlighted fields.',
      );
    }
    return false;
  }

  void _scrollToField(String fieldKey) {
    final keys = {
      'customer': _customerFieldKey,
      'shippingNo': _shippingNoFieldKey,
      'consignor': _consignorFieldKey,
      'consignee': _consigneeFieldKey,
      'vehicle': _vehicleFieldKey,
      'driver': _driverFieldKey,
      'transporter': _transporterFieldKey,
      'route': _routeFieldKey,
      'deliveryType': _deliveryTypeFieldKey,
      'freight': _freightFieldKey,
      'payType': _payTypeFieldKey,
      'expressDriver': _incentiveFieldKey,
      'extraPointDriver': _incentiveFieldKey,
    };
    final ctx = keys[fieldKey]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
      // Land the field ~25% down the viewport so its label *and* the newly
      // shown inline error stay clear of the fold on narrow screens.
      alignment: 0.25,
    );
  }

  /// A read-only, disabled-looking amount box used for the auto-computed Vistar
  /// margin cells in the incentive section.
  Widget _readonlyAmount(double value) {
    return InputDecorator(
      decoration: const InputDecoration(
        enabled: false,
        suffixIcon: Icon(Icons.lock_outline, color: AppColors.slate, size: 16),
      ),
      child: Text(
        inr(value),
        style: const TextStyle(
          fontSize: AppType.body,
          color: AppColors.slate,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// Re-reads the LR being edited and replaces [_editing] with it, so the
  /// optimistic-lock versions the next save sends are the server's current
  /// ones. Leaves every form field untouched.
  ///
  /// Best-effort: on a create, or if the re-read itself fails (the network is
  /// down, which is often why the save failed), the caller simply reports the
  /// original error unchanged rather than promising a retry that cannot work.
  Future<bool> _refreshEditingSnapshot() async {
    if (!_isEdit || _editing == null) return false;
    try {
      final fresh = await ref.read(lrRepositoryProvider).getById(_editing!.id);
      if (!mounted) return false;
      _editing = fresh;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _save() async {
    // Guardrail: an LR that has been sent to Accounts for payment is locked and
    // cannot be edited (the Edit button is hidden, this also blocks a direct
    // /edit deep-link) — EXCEPT for a super admin, who may edit an LR at any
    // stage. The backend allows the super-admin edit (no sent-for-payment block;
    // the delivered lock is bypassed for admins).
    final isSuperAdmin =
        ref.read(currentUserProvider)?.canEditLrDetails ?? false;
    if (_isEdit && (_editing?.sentForPayment ?? false) && !isSuperAdmin) {
      MasterActions.showError(
        context,
        'This LR has been sent for payment and can no longer be edited.',
      );
      return;
    }
    // Editing, but the LR never loaded: saving would take the CREATE branch
    // below and make a second copy of the LR with whatever the form holds.
    if (_isEdit && _editing == null) {
      MasterActions.showError(
        context,
        'This LR could not be loaded, so it cannot be saved. Go back and open it again.',
      );
      return;
    }
    if (!_validateMandatory()) return;
    // A manual LR number with a wrong format, or one an LR already has, is not
    // sent. One still being checked (or that could not be) is — the server
    // checks it again either way.
    final manualBlocker = _isEdit ? null : _manualNumber?.blocker;
    if (manualBlocker != null) {
      MasterActions.showError(context, manualBlocker);
      return;
    }

    setState(() => _saving = true);
    final notifier = ref.read(lrListProvider.notifier);
    final ewbs = _buildEwbs();

    // 1) Save the LR itself. A failure here is fatal — stay on the form.
    LorryReceipt result;
    try {
      if (_isEdit && _editing != null) {
        result = await notifier.updateLr(
          _editing!.id,
          _editing!.version,
          _buildPayload(_lrDate ?? _editing!.date),
          ewbs: ewbs,
        );
      } else {
        result = await notifier.create(
          _buildPayload(_lrDate ?? DateTime.now()),
          ewbs: ewbs,
          idempotencyKey: _idempotencyKey,
        );
      }
    } catch (e) {
      // Re-read the LR before reporting, so the NEXT press of Save carries the
      // current optimistic-lock versions.
      //
      // Without this a save could fail in a way that cannot be retried. Two
      // routes into that: someone changed the LR while this form was open (a
      // status change bumps the version and sends no If-Match, so it always
      // wins), or the save itself got halfway — the LR PATCH lands, its version
      // moves, and a later step throws. Either way the form was left holding a
      // version the server had already moved past, and every retry answered 412.
      //
      // Only `_editing` is refreshed, never the form fields: it supplies the
      // ids and versions, and re-running _hydrate() here would throw away
      // everything the user had just typed.
      final refreshed = await _refreshEditingSnapshot();
      // Someone saved an LR with this manual number in the meantime: show it
      // on the number field too.
      if (mounted && asApiException(e)?.code == 'LR_NUMBER_TAKEN') {
        setState(() => _numberRecheck++);
      }
      if (mounted) {
        MasterActions.showError(
          context,
          // Saving again only helps once the number is changed.
          refreshed && asApiException(e)?.code == 'EWB_NUMBER_TAKEN'
              ? '${MasterActions.messageFor(e)}\n\nYour other changes are '
                    'saved. Correct the e-way bill number and save again.'
              : refreshed
              ? '${MasterActions.messageFor(e)}\n\nThe latest version has been '
                    'loaded — press Save again to apply your changes.'
              : e,
        );
        setState(() => _saving = false);
      }
      return;
    }

    // 2) Upload attachments — best-effort. Never re-create the LR over this.
    String? attachError;
    try {
      await _uploadNewFiles(result.id);
    } catch (e) {
      attachError = MasterActions.messageFor(e);
    }

    if (!mounted) return;
    final verb = _isEdit ? 'updated' : 'created';
    final aboveBase =
        _route != null &&
        _route!.baseRate > 0 &&
        _toDouble(_freightCtrl) > _route!.baseRate;
    final note = aboveBase
        ? ' · Freight above base rate — supervisor alerted'
        : '';
    if (attachError == null) {
      _showResult(
        'LR ${result.number} $verb successfully$note',
        warning: aboveBase,
      );
    } else {
      _showResult(
        'LR ${result.number} $verb, but an attachment failed: $attachError',
        warning: true,
      );
    }
    _leaving = true;
    _dropDraft();
    // The LR page this edit was opened from still holds the LR as it was.
    ref.invalidate(lrDetailProvider(result.id));
    context.go('/lrs/${result.id}');
  }

  /// Best-effort preview of the number the server will assign. The real number
  /// is reserved atomically on save — this just bumps the latest LR's trailing
  /// sequence so the operator can see the likely number while filling the form.

  // We store the picked wall-clock AS UTC so the In/Out time never shifts with
  // the viewer's timezone — so format/serialise from the raw fields, no toLocal.
  String _fmtDateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year % 100} · ${two(d.hour)}:${two(d.minute)}';
  }

  String _isoWall(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day, d.hour, d.minute).toIso8601String();

  /// A tappable field that picks a date then a time, returning a DateTime.
  Widget _dateTimeField({
    required DateTime? value,
    required ValueChanged<DateTime?> onChanged,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final now = DateTime.now();
        final date = await showDatePicker(
          context: context,
          initialDate: value ?? now,
          firstDate: DateTime(now.year - 1),
          lastDate: DateTime(now.year + 1),
        );
        if (date == null || !mounted) return;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(value ?? now),
        );
        onChanged(
          DateTime(
            date.year,
            date.month,
            date.day,
            time?.hour ?? 0,
            time?.minute ?? 0,
          ),
        );
      },
      child: InputDecorator(
        isEmpty: value == null,
        decoration: const InputDecoration(
          suffixIcon: Icon(
            Icons.event_outlined,
            color: AppColors.slate,
            size: 20,
          ),
        ),
        child: Text(
          value == null ? 'Pick date & time' : _fmtDateTime(value),
          style: TextStyle(
            fontSize: AppType.body,
            color: value == null ? AppColors.slate : AppColors.ink,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final consignorParties = ref.watch(consignorPartiesProvider);
    final consigneeParties = ref.watch(consigneePartiesProvider);
    final vehicles = ref.watch(vehiclesProvider);
    final transporters = ref.watch(transportersProvider);
    final drivers = ref.watch(driversProvider);
    final routes = ref.watch(routesProvider);
    final lookups = ref.watch(lookupsMapProvider);

    final payTypes = lookupList(lookups, 'PAY_TYPE');
    final deliveryTypes = lookupList(lookups, 'DELIVERY_TYPE');
    final packageTypes = lookupList(lookups, 'PACKAGE_TYPE');
    final advancePaidByList = lookupList(lookups, 'ADVANCE_PAID_BY');
    final ewbLoadList = lookupList(lookups, 'EWB_LOAD_TYPE');
    // "Trip Lead By" is now an app user, sourced from GET /users/basic. The
    // list is empty until the backend exposes that endpoint to LR-creating
    // roles, in which case the picker simply shows no options.
    final tripLeadUsersAsync = ref.watch(basicUsersProvider);
    final tripLeadUsers = tripLeadUsersAsync.valueOrNull ?? const <UserRef>[];
    final tripLeadUsersLoading = tripLeadUsersAsync.isLoading;

    final canViewTransporterRate = _canViewTransporterRate;
    final canViewVistarMargin = _canViewVistarMargin;
    final canAddVehicle = _canManageVehicles;
    final canAddDriver = _canManageDrivers;
    final canAddTransporter = _canManageTransporters;
    final canAddRoute = _canManageRoutes;

    // Preview LR number: prefer the backend-authoritative value (mirrors the
    // real counter, incl. the auto-heal max-used bump). Empty while it loads or
    // if it fails: the number is given on save either way.
    final backendPreview = _isEdit ? null : ref.watch(nextLrNumberProvider);
    final previewNumber = _isEdit
        ? (_editing?.number ?? '')
        : ((backendPreview?.asData?.value.isNotEmpty ?? false)
              ? backendPreview!.asData!.value
              : '');

    final scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            AppTopbar(
              title: _isEdit
                  ? 'Edit LR ${_editing?.number ?? ''}'
                  : 'Create Lorry Receipt',
              subtitle: _isEdit
                  ? 'Updating existing LR'
                  : 'Number is auto-generated by the server on save',
              actions: [
                AppButton(
                  label: 'Cancel',
                  kind: BtnKind.ghost,
                  onPressed: _cancel,
                ),
                AppButton(
                  label: _saving
                      ? 'Saving…'
                      : (_isEdit ? 'Save Changes' : 'Save LR'),
                  icon: Icons.save_outlined,
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
            if (_loading)
              const Expanded(child: PageSkeleton(shape: SkeletonShape.form))
            else
              // Rebuilt as the typed-in fields change, so the ticks keep up
              // (picked fields already rebuild the whole form).
              ListenableBuilder(
                listenable: Listenable.merge([
                  _customerCtrl,
                  for (final e in _ewbs) e.number,
                  _freightCtrl,
                  for (final inv in _invoices) inv.invoiceNo,
                ]),
                builder: (context, _) => FormStepsBar(
                  steps: _steps(),
                  current: _currentStep,
                  onTap: _goToStep,
                ),
              ),
            if (!_loading)
              Expanded(
                child: SingleChildScrollView(
                  controller: _formScroll,
                  // Tighter padding on phones to reclaim horizontal space.
                  padding: AppSpacing.pageInsets(context),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_offeredDraft case final d?)
                        _DraftBanner(
                          savedAt: d.savedAt,
                          restoring: _restoring,
                          onRestore: _restoreDraft,
                          onDiscard: _discardDraft,
                        ),
                      LrNumberBanner(
                        isEdit: _isEdit,
                        number: previewNumber,
                        recheck: _numberRecheck,
                        // Only for whom the super admin allowed it (migration 218).
                        allowManual:
                            ref
                                .watch(currentUserProvider)
                                ?.canEnterManualLrNumber ??
                            false,
                        onManualChanged: (e) => _manualNumber = e,
                        restoredManual: _restoredManual,
                      ),
                      const SizedBox(height: 16),
                      SpecialVehicleToggle(
                        value: _special,
                        onChanged: (v) => setState(() => _special = v),
                      ),
                      const SizedBox(height: 16),
                      _templateBar(),
                      const SizedBox(height: 24),
                      _stepMarker(0),
                      _customerCard(),
                      const SizedBox(height: 24),
                      _stepMarker(1),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SectionTitle(
                              icon: Icons.swap_horiz_outlined,
                              title: 'Parties',
                            ),
                            _grid(2, [
                              LabeledField(
                                key: _consignorFieldKey,
                                label: 'Consignor/Sender',
                                required: true,
                                errorText: _fieldErrors['consignor'],
                                child: SearchableField<Party>(
                                  value: _consignor,
                                  options: consignorParties,
                                  labelOf: (p) => p.name,
                                  subtitleOf: (p) => p.gst.isNotEmpty
                                      ? 'GST ${p.gst}'
                                      : p.city,
                                  hintText: 'Select consignor',
                                  dialogTitle: 'Select Consignor',
                                  onChanged: (v) => setState(() {
                                    _consignor = v;
                                    if (v != null) {
                                      _fieldErrors.remove('consignor');
                                    }
                                  }),
                                ),
                              ),
                              LabeledField(
                                key: _consigneeFieldKey,
                                label: 'Consignee/Receiver',
                                required: true,
                                errorText: _fieldErrors['consignee'],
                                child: SearchableField<Party>(
                                  value: _consignee,
                                  options: consigneeParties,
                                  labelOf: (p) => p.name,
                                  subtitleOf: (p) => p.gst.isNotEmpty
                                      ? 'GST ${p.gst}'
                                      : p.city,
                                  hintText: 'Select consignee',
                                  dialogTitle: 'Select Consignee',
                                  onChanged: (v) => setState(() {
                                    _consignee = v;
                                    if (v != null) {
                                      _fieldErrors.remove('consignee');
                                    }
                                  }),
                                ),
                              ),
                            ]),
                            // Single point is the default; two-point only for
                            // whom the super admin allowed it (migration 222).
                            if (_canTwoPointDelivery ||
                                _deliveryPoints == 2) ...[
                              const SizedBox(height: 16),
                              DeliveryPointsSection(
                                points: _deliveryPoints,
                                first: _consignee,
                                second: _secondConsignee,
                                options: consigneeParties,
                                errorText: _fieldErrors['secondConsignee'],
                                onPointsChanged: (v) => setState(() {
                                  _deliveryPoints = v;
                                  if (v == 1) _secondConsignee = null;
                                  _fieldErrors.remove('secondConsignee');
                                }),
                                onSecondChanged: (v) => setState(() {
                                  _secondConsignee = v;
                                  if (v != null) {
                                    _fieldErrors.remove('secondConsignee');
                                  }
                                }),
                              ),
                            ],
                            if (_consignor != null) ...[
                              const SizedBox(height: 8),
                              _autoFillStrip(
                                '${_consignor!.address} · GST: ${_consignor!.gst}',
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _stepMarker(2),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionTitle(
                              icon: Icons.local_shipping_outlined,
                              title: 'Vehicle & Route',
                              trailing: canAddVehicle
                                  ? AppButton(
                                      label: 'Add Vehicle',
                                      icon: Icons.add_outlined,
                                      kind: BtnKind.soft,
                                      small: true,
                                      onPressed: () => _addVehicleInline(),
                                    )
                                  : null,
                            ),
                            _grid(2, [
                              LabeledField(
                                key: _vehicleFieldKey,
                                label: 'Vehicle',
                                required: true,
                                errorText: _fieldErrors['vehicle'],
                                child: SearchableField<Vehicle>(
                                  value: _vehicle,
                                  options: vehicles,
                                  clearable: true,
                                  labelOf: (v) => v.type.isEmpty
                                      ? v.number
                                      : '${v.number} · ${v.type}',
                                  hintText: 'Select vehicle',
                                  dialogTitle: 'Select Vehicle',
                                  onAddNew: canAddVehicle
                                      ? _addVehicleInline
                                      : null,
                                  addNewLabel: 'Add new vehicle',
                                  onChanged: (v) =>
                                      setState(() => _onVehicleSelected(v)),
                                ),
                              ),
                              LabeledField(
                                key: _driverFieldKey,
                                label: 'Driver',
                                required: true,
                                errorText: _fieldErrors['driver'],
                                child: SearchableField<Driver>(
                                  value: _driver,
                                  options: drivers,
                                  clearable: true,
                                  labelOf: (d) => d.mobile.trim().isEmpty
                                      ? d.name
                                      : '${d.name} · ${d.mobile.trim()}',
                                  subtitleOf: (d) => d.mobile.trim().isEmpty
                                      ? 'No mobile — cannot be tracked'
                                      : d.mobile,
                                  hintText: 'Select driver',
                                  dialogTitle: 'Select Driver',
                                  onAddNew: canAddDriver
                                      ? _addDriverInline
                                      : null,
                                  addNewLabel: 'Add new driver',
                                  onChanged: (v) => setState(() {
                                    _driver = v;
                                    _fieldErrors.remove('driver');
                                  }),
                                ),
                              ),
                              LabeledField(
                                key: _transporterFieldKey,
                                label: 'Transporter',
                                required: true,
                                errorText: _fieldErrors['transporter'],
                                child: SearchableField<Transporter>(
                                  value: _transporter,
                                  options: transporters,
                                  clearable: true,
                                  labelOf: (t) => t.name,
                                  subtitleOf: (t) => t.pan,
                                  hintText: 'Select transporter',
                                  dialogTitle: 'Select Transporter',
                                  onAddNew: canAddTransporter
                                      ? _addTransporterInline
                                      : null,
                                  addNewLabel: 'Add new transporter',
                                  onChanged: (v) =>
                                      setState(() => _selectTransporter(v)),
                                ),
                              ),
                              LabeledField(
                                key: _routeFieldKey,
                                label: 'Route',
                                required: true,
                                errorText: _fieldErrors['route'],
                                child: SearchableField<RouteMaster>(
                                  value: _route,
                                  options: routes,
                                  clearable: true,
                                  labelOf: (r) => r.name,
                                  // The same From → To exists several times,
                                  // separated only by vehicle type and capacity
                                  // (each a separately negotiated rate), so the
                                  // name alone is not enough to pick by. The
                                  // picker searches the subtitle too, which
                                  // makes "12 MT" or "407" a usable query.
                                  subtitleOf: (r) => r.specLine,
                                  hintText: 'Select route',
                                  dialogTitle: 'Select Route',
                                  // The route form has no single "name" field
                                  // (From/To are picked on a map), so the typed
                                  // text isn't carried over.
                                  onAddNew: canAddRoute
                                      ? (_) => _addRouteInline()
                                      : null,
                                  addNewLabel: 'Add new route',
                                  onChanged: (v) =>
                                      setState(() => _selectRoute(v)),
                                ),
                              ),
                              LabeledField(
                                label: 'Vehicle In Date/Time',
                                child: _dateTimeField(
                                  value: _inDateTime,
                                  onChanged: (v) =>
                                      setState(() => _inDateTime = v),
                                ),
                              ),
                              LabeledField(
                                label: 'Vehicle Out Date/Time',
                                child: _dateTimeField(
                                  value: _outDateTime,
                                  onChanged: (v) =>
                                      setState(() => _outDateTime = v),
                                ),
                              ),
                              LabeledField(
                                key: _deliveryTypeFieldKey,
                                label: 'Delivery Type',
                                required: true,
                                errorText: _fieldErrors['deliveryType'],
                                child: _lookupDropdown(
                                  value: _deliveryType,
                                  options: deliveryTypes,
                                  onChanged: (v) => setState(() {
                                    _deliveryType = v;
                                    if (v != null) {
                                      _fieldErrors.remove('deliveryType');
                                    }
                                  }),
                                ),
                              ),
                            ]),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _stepMarker(3),
                      _invoiceGoodsCard(packageTypes),
                      const SizedBox(height: 24),
                      _stepMarker(4),
                      _ewbCard(ewbLoadList),
                      const SizedBox(height: 24),
                      _stepMarker(5),
                      _attachmentsCard(),
                      const SizedBox(height: 24),
                      _stepMarker(6),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SectionTitle(
                              icon: Icons.calculate_outlined,
                              title: 'Freight & Payment',
                            ),
                            _grid(3, [
                              if (canViewTransporterRate)
                                LabeledField(
                                  key: _freightFieldKey,
                                  label: 'Freight',
                                  required: true,
                                  errorText: _fieldErrors['freight'],
                                  child: TextFormField(
                                    controller: _freightCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {
                                      if (_toDouble(_freightCtrl) > 0) {
                                        _fieldErrors.remove('freight');
                                      }
                                    }),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Door Delivery',
                                  child: TextFormField(
                                    controller: _doorCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Handling',
                                  child: TextFormField(
                                    controller: _handlingCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Insurance',
                                  child: TextFormField(
                                    controller: _insuranceCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Additional Freight Charges',
                                  child: TextFormField(
                                    controller: _additionalFreightCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Halting Charge',
                                  child: TextFormField(
                                    controller: _haltingChargeCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              // Migration 222: for whom the super admin allowed
                              // it; an amount already on the LR stays visible.
                              if (canViewTransporterRate &&
                                  (_canAddExtraCharges ||
                                      _toDouble(_detentionCtrl) > 0))
                                LabeledField(
                                  label: 'Detention Charges',
                                  child: TextFormField(
                                    key: const ValueKey('detention-charges'),
                                    controller: _detentionCtrl,
                                    enabled: _canAddExtraCharges,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Mathadi',
                                  child: TextFormField(
                                    controller: _mathadiCtrl,
                                    keyboardType: TextInputType.number,
                                  ),
                                ),
                              // The Advance AMOUNT field is intentionally hidden:
                              // the advance is expressed as a percentage here and
                              // the actual rupee figure is computed + released by
                              // Accounts. _advanceCtrl is still kept (0 on create,
                              // prefilled + preserved on edit) so an already-paid
                              // advance is never lost when an LR is edited.
                              //
                              // Carried from the selected transporter, editable
                              // for this one LR. The helper text previews what
                              // Accounts will actually release, so the operator
                              // sees rupees alongside the percentage.
                              if (canViewTransporterRate)
                                LabeledField(
                                  label: 'Advance %',
                                  child: TextFormField(
                                    controller: _advancePctCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    validator: _validateAdvancePercent,
                                    decoration: InputDecoration(
                                      suffixText: '%',
                                      helperText: _advancePreview > 0
                                          ? 'Releases ${inr(_advancePreview)} of ${inr(_toDouble(_freightCtrl))}'
                                          : 'Of the transporter freight',
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              LabeledField(
                                label: 'Advance Paid By',
                                child: _lookupDropdown(
                                  value: _advancePaidBy,
                                  options: advancePaidByList,
                                  onChanged: (v) =>
                                      setState(() => _advancePaidBy = v),
                                ),
                              ),
                              LabeledField(
                                label: 'Trip Lead By',
                                child: SearchableField<UserRef>(
                                  value: _tripLeadUser,
                                  options: tripLeadUsers,
                                  labelOf: (u) => u.name,
                                  hintText: tripLeadUsersLoading
                                      ? 'Loading users…'
                                      : 'Select user',
                                  dialogTitle: 'Select trip lead',
                                  clearable: true,
                                  onChanged: (v) =>
                                      setState(() => _tripLeadUser = v),
                                ),
                              ),
                              LabeledField(
                                key: _payTypeFieldKey,
                                label: 'Pay Type',
                                required: true,
                                errorText: _fieldErrors['payType'],
                                child: _lookupDropdown(
                                  value: _payType,
                                  options: payTypes,
                                  onChanged: (v) => setState(() {
                                    _payType = v;
                                    if (v != null) {
                                      _fieldErrors.remove('payType');
                                    }
                                  }),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 16),
                            LabeledField(
                              label: 'Remarks',
                              child: TextFormField(
                                controller: _remarksCtrl,
                                maxLines: 2,
                                decoration: const InputDecoration(
                                  hintText: 'Optional notes',
                                ),
                              ),
                            ),
                            if (canViewTransporterRate ||
                                canViewVistarMargin) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.plum.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  children: [
                                    if (canViewVistarMargin)
                                      _summaryRow(
                                        'Vistar Margin (auto)',
                                        inr(_vistarMargin),
                                      ),
                                    if (canViewTransporterRate) ...[
                                      _summaryRow(
                                        'Total',
                                        inr(_total),
                                        emphasis: true,
                                      ),
                                      _summaryRow(
                                        'Balance',
                                        inr(_balance),
                                        emphasis: true,
                                        color: AppColors.danger,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                            if (canViewTransporterRate) ...[
                              SizedBox(key: _incentiveFieldKey, height: 20),
                              const SectionTitle(
                                icon: Icons.volunteer_activism_outlined,
                                title: 'Incentive Charges (from Client)',
                              ),
                              const Padding(
                                padding: EdgeInsets.only(top: 4, bottom: 8),
                                child: Text(
                                  'Extra amount the client pays as an incentive. '
                                  'Enter the total received and the share for the '
                                  'driver — the rest is Vistar margin. The driver '
                                  'share is paid with the balance (after POD).',
                                  style: TextStyle(
                                    color: AppColors.slate,
                                    fontSize: AppType.small,
                                  ),
                                ),
                              ),
                              _grid(3, [
                                // Express: for whom the super admin allowed
                                // extra charges (migration 222).
                                if (_canAddExtraCharges) ...[
                                  LabeledField(
                                    label: 'Express Charges (Client)',
                                    child: TextFormField(
                                      controller: _expressChargesCtrl,
                                      keyboardType: TextInputType.number,
                                      onChanged: (_) => setState(() {
                                        _fieldErrors.remove('expressDriver');
                                      }),
                                    ),
                                  ),
                                  LabeledField(
                                    label: "Express — Driver's Share",
                                    errorText: _fieldErrors['expressDriver'],
                                    child: TextFormField(
                                      controller: _expressDriverCtrl,
                                      keyboardType: TextInputType.number,
                                      onChanged: (_) => setState(() {
                                        _fieldErrors.remove('expressDriver');
                                      }),
                                    ),
                                  ),
                                  if (canViewVistarMargin)
                                    LabeledField(
                                      label: 'Express — Vistar Margin',
                                      child: _readonlyAmount(
                                        _expressVistarMargin,
                                      ),
                                    ),
                                ],
                                LabeledField(
                                  label: 'Extra Point Delivery (Client)',
                                  child: TextFormField(
                                    controller: _extraPointDeliveryCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {
                                      _fieldErrors.remove('extraPointDriver');
                                    }),
                                  ),
                                ),
                                LabeledField(
                                  label: "Extra Point — Driver's Share",
                                  errorText: _fieldErrors['extraPointDriver'],
                                  child: TextFormField(
                                    controller: _extraPointDriverCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {
                                      _fieldErrors.remove('extraPointDriver');
                                    }),
                                  ),
                                ),
                                if (canViewVistarMargin)
                                  LabeledField(
                                    label: 'Extra Point — Vistar Margin',
                                    child: _readonlyAmount(
                                      _extraPointVistarMargin,
                                    ),
                                  ),
                              ]),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.ok.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  children: [
                                    _summaryRow(
                                      'Driver Incentive (paid with balance)',
                                      inr(_driverIncentiveTotal),
                                      emphasis: true,
                                    ),
                                    if (canViewVistarMargin)
                                      _summaryRow(
                                        'Vistar Incentive Margin',
                                        inr(_incentiveVistarMargin),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return PopScope(
      // Back (phone button / gesture) asks first when there are changes.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Listener(
        onPointerDown: (_) => _baseline ??= _fingerprint(),
        child: scaffold,
      ),
    );
  }

  // LR date picker. Left untouched it stays on "today (auto)" and the system
  // date is applied at save time; pick a date to override it.
  Widget _lrDateField() {
    final d = _lrDate;
    return LabeledField(
      label: 'LR Date',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          final now = DateTime.now();
          // Back-dating is capped at one calendar day — see lrDateFloor. It
          // crosses a month or year end normally, so on the 1st the previous
          // month's last day is still selectable. An LR already dated earlier
          // (edit mode) lowers the floor to its own date so the picker still
          // opens on it.
          final firstDate = lrDateFloor(
            now,
            existing: _isEdit ? (_lrDate ?? _editing?.date) : null,
          );
          final picked = await showDatePicker(
            context: context,
            initialDate: _lrDate ?? now,
            firstDate: firstDate,
            lastDate: DateTime(now.year + 1),
          );
          if (picked != null) setState(() => _lrDate = picked);
        },
        child: InputDecorator(
          isEmpty: d == null,
          decoration: const InputDecoration(
            suffixIcon: Icon(
              Icons.event_outlined,
              color: AppColors.slate,
              size: 20,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  d == null
                      ? '${formatDate(DateTime.now())}  ·  today (auto)'
                      : formatDate(d),
                  style: TextStyle(
                    fontSize: AppType.body,
                    color: d == null ? AppColors.slate : AppColors.ink,
                  ),
                ),
              ),
              if (d != null)
                InkWell(
                  onTap: () => setState(() => _lrDate = null),
                  borderRadius: BorderRadius.circular(24),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_outlined,
                      size: 16,
                      color: AppColors.slate,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _customerCard() {
    final customers = ref.watch(customerPartiesProvider);
    // _customerCtrl is the source of truth for customer_name. Show the matching
    // customer-tagged party if there is one; otherwise show the raw entered/saved
    // name (e.g. an edit-loaded LR whose customer isn't a party yet).
    final name = _customerCtrl.text.trim();
    Party? selected = _customer;
    if (selected == null && name.isNotEmpty) {
      selected =
          _byCustomerName(customers, name) ??
          Party(
            id: '',
            name: _customerCtrl.text,
            gst: '',
            city: '',
            address: '',
            contact: '',
            mobile: '',
            email: '',
          );
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.person_outline,
            title: 'Customer',
            trailing: AppButton(
              label: 'Add Customer',
              icon: Icons.add_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: _addCustomerInline,
            ),
          ),
          _grid(3, [
            _lrDateField(),
            LabeledField(
              key: _customerFieldKey,
              label: 'Customer Name',
              required: true,
              errorText: _fieldErrors['customer'],
              child: SearchableField<Party>(
                value: selected,
                options: customers,
                clearable: true,
                labelOf: (c) => c.name,
                subtitleOf: (c) => c.gst.isNotEmpty ? 'GST ${c.gst}' : c.city,
                hintText: 'Billing / customer name',
                dialogTitle: 'Select Customer',
                onChanged: (c) => setState(() {
                  _customer = c;
                  _customerCtrl.text = c?.name ?? '';
                  if (_customerCtrl.text.trim().isNotEmpty) {
                    _fieldErrors.remove('customer');
                  }
                }),
              ),
            ),

            // Endurance prints a Shipping No on its tax invoice and wants it on
            // the LR: shown and required only for an Endurance customer.
            if (isEnduranceCustomer(_customerCtrl.text))
              LabeledField(
                key: _shippingNoFieldKey,
                label: 'Shipping No',
                required: true,
                errorText: _fieldErrors['shippingNo'],
                child: TextFormField(
                  controller: _shippingNoCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    hintText: 'From the Endurance tax invoice',
                    counterText: '',
                  ),
                  onChanged: (_) {
                    if (_fieldErrors.containsKey('shippingNo')) {
                      setState(() => _fieldErrors.remove('shippingNo'));
                    }
                  },
                ),
              ),
            LabeledField(
              label: 'Order No. (Ord. by Mr.)',
              child: TextFormField(
                controller: _orderNoCtrl,
                decoration: const InputDecoration(
                  hintText: 'Customer order / reference no.',
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _templateBar() {
    final templates = ref.watch(templatesProvider);
    LrTemplate? selected;
    if (_appliedTemplate != null) {
      for (final t in templates) {
        if (t.id == _appliedTemplate!.id) selected = t;
      }
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(
            icon: Icons.bookmark_outline,
            title: 'LR Templates',
          ),
          LayoutBuilder(
            builder: (context, c) {
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    // Fixed 340 only when there's room; otherwise fill width
                    // so it can't overflow a narrow phone.
                    width: c.maxWidth >= 620 ? 340 : c.maxWidth,
                    child: SearchableField<LrTemplate>(
                      value: selected,
                      options: templates,
                      labelOf: (t) => t.title,
                      hintText: 'Select a template to pre-fill',
                      dialogTitle: 'Select Template',
                      onChanged: (t) {
                        if (t != null) _applyTemplate(t);
                      },
                    ),
                  ),
                  AppButton(
                    label: 'Save as Template',
                    icon: Icons.save_alt_outlined,
                    kind: BtnKind.soft,
                    small: true,
                    onPressed: _saveAsTemplate,
                  ),
                  AppButton(
                    label: 'Manage',
                    icon: Icons.settings_outlined,
                    kind: BtnKind.ghost,
                    small: true,
                    onPressed: _manageTemplates,
                  ),
                ],
              );
            },
          ),
          if (templates.isEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'No templates yet — fill the form and tap “Save as Template” to reuse it later.',
              style: TextStyle(color: AppColors.slate, fontSize: AppType.small),
            ),
          ],
        ],
      ),
    );
  }

  Widget _lookupDropdown({
    required LookupValue? value,
    required List<LookupValue> options,
    required ValueChanged<LookupValue?> onChanged,
  }) {
    return SearchableField<LookupValue>(
      value: value,
      options: options,
      labelOf: (v) => v.label,
      hintText: 'Select',
      onChanged: onChanged,
    );
  }

  Widget _ewbCard(List<LookupValue> loadTypes) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.qr_code_2_outlined,
            title: _ewbs.length == 1
                ? 'E-Way Bill'
                : 'E-Way Bills (${_ewbs.length})',
            trailing: AppButton(
              label: 'Add E-Way Bill',
              icon: Icons.add_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: _addEwb,
            ),
          ),
          for (final (i, e) in _ewbs.indexed)
            Padding(
              key: ObjectKey(e),
              padding: EdgeInsets.only(top: i == 0 ? 0 : 16),
              child: Row(
                children: [
                  Expanded(
                    child: _grid(2, [
                      LabeledField(
                        label: _ewbs.length == 1
                            ? 'EWB Number (12/14 digits)'
                            : 'EWB ${i + 1} (12/14 digits)',
                        child: TextFormField(
                          controller: e.number,
                          focusNode: e.focus,
                          keyboardType: TextInputType.number,
                          maxLength: ewbMaxLength,
                          decoration: const InputDecoration(
                            counterText: '',
                            hintText: 'Optional',
                          ),
                          validator: (_) => _validateEwb(e),
                        ),
                      ),
                      LabeledField(
                        label: 'Load Type',
                        child: _lookupDropdown(
                          value: e.load,
                          options: loadTypes,
                          onChanged: (v) => setState(() => e.load = v),
                        ),
                      ),
                      _ewbValidUpto(e),
                    ]),
                  ),
                  if (_ewbs.length > 1)
                    IconButton(
                      tooltip: 'Remove e-way bill',
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: AppColors.danger,
                      ),
                      onPressed: () => _removeEwb(e),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The bill's real last day, as printed on it. Optional: without it the
  /// server assumes 15 days, and the field says so.
  Widget _ewbValidUpto(_EwbForm row) => LabeledField(
    label: 'Valid Upto',
    child: FormField<DateTime>(
      // The server refuses a new bill whose day has passed, but only after the
      // LR itself is saved. A saved bill may be corrected to any day.
      validator: (_) {
        final date = row.validUpto;
        return date != null && !row.isBlank && _savedEwb(row) == null
            ? (date.isBefore(_today()) ? 'This bill has expired' : null)
            : null;
      },
      builder: (field) => ListenableBuilder(
        listenable: row.number,
        builder: (context, _) {
          final saved = _savedEwb(row);
          final date = row.validUpto ?? saved?.expiry;
          void set(DateTime? d) {
            setState(() => row.validUpto = d);
            field.validate();
          }

          return InkWell(
            key: const ValueKey('ewb-valid-upto'),
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              final today = _today();
              final first = saved == null
                  ? today
                  : DateTime(today.year - 1, today.month, today.day);
              final last = DateTime(today.year + 1, today.month, today.day);
              final open = date ?? today;
              final picked = await showDatePicker(
                context: context,
                helpText: 'Valid upto, as printed on the e-way bill',
                initialDate: open.isBefore(first)
                    ? first
                    : (open.isAfter(last) ? last : open),
                firstDate: first,
                lastDate: last,
              );
              if (picked != null && mounted) set(picked);
            },
            child: InputDecorator(
              decoration: InputDecoration(
                errorText: field.errorText,
                helperText: date == null && !row.isBlank
                    ? 'If left empty, 15 days are assumed'
                    : null,
                suffixIcon: const Icon(
                  Icons.event_outlined,
                  color: AppColors.slate,
                  size: 20,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      date == null ? 'Optional' : formatDate(date),
                      style: TextStyle(
                        fontSize: AppType.body,
                        color: date == null ? AppColors.slate : AppColors.ink,
                      ),
                    ),
                  ),
                  if (row.validUpto != null)
                    Tooltip(
                      message: 'Remove the date',
                      child: InkWell(
                        onTap: () => set(null),
                        borderRadius: BorderRadius.circular(24),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close_outlined,
                            size: 16,
                            color: AppColors.slate,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Widget _invoiceGoodsCard(List<LookupValue> packageTypes) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.inventory_2_outlined,
            title: 'Invoice & Goods',
            trailing: AppButton(
              label: 'Add Invoice',
              icon: Icons.add_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: () => setState(() => _invoices.add(_InvoiceForm())),
            ),
          ),
          for (int i = 0; i < _invoices.length; i++)
            _invoiceBlock(i, packageTypes),
        ],
      ),
    );
  }

  Widget _invoiceBlock(int i, List<LookupValue> packageTypes) {
    final inv = _invoices[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Invoice ${i + 1}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              if (_invoices.length > 1)
                IconButton(
                  tooltip: 'Remove invoice',
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: AppColors.danger,
                  ),
                  onPressed: () => setState(() {
                    _invoices[i].dispose();
                    _invoices.removeAt(i);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _grid(2, [
            LabeledField(
              label: 'Invoice No',
              child: TextFormField(controller: inv.invoiceNo),
            ),
            LabeledField(
              label: 'ASN (optional)',
              child: TextFormField(controller: inv.asn),
            ),
          ]),
          const SizedBox(height: 8),
          for (int j = 0; j < inv.parts.length; j++)
            _partBlock(inv, j, packageTypes),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              label: 'Add Part Description',
              icon: Icons.add_outlined,
              kind: BtnKind.ghost,
              small: true,
              onPressed: () => setState(() => inv.parts.add(_PartLineForm())),
            ),
          ),
        ],
      ),
    );
  }

  // Part Description is master-backed: picking an entry auto-fills Nature of
  // Goods + Package Type when those are still blank (manual overrides win).
  // The pencil affordance keeps free-text entry for values not in the master,
  // since part_description still ships to the API as plain text.
  Widget _partDescriptionField(
    _PartLineForm p,
    List<LookupValue> packageTypes,
  ) {
    final parts = ref.watch(partDescriptionsProvider);
    final text = p.partDescription.text;
    final selected = parts.where((pd) => pd.name == text).firstOrNull;
    // Render a custom-typed value (not in the master) as the field value too,
    // so the picker still shows what the operator entered.
    final display =
        selected ?? (text.isEmpty ? null : PartDescription(name: text));

    return Stack(
      children: [
        SearchableField<PartDescription>(
          value: display,
          options: parts,
          labelOf: (pd) => pd.name,
          subtitleOf: (pd) => pd.natureOfGoods ?? '',
          hintText: 'Select part',
          dialogTitle: 'Part Description',
          onChanged: (picked) {
            if (picked == null) return;
            setState(() {
              p.partDescription.text = picked.name;
              if (p.nature.text.trim().isEmpty &&
                  (picked.natureOfGoods?.isNotEmpty ?? false)) {
                p.nature.text = picked.natureOfGoods!;
              }
              if (p.packageType == null &&
                  picked.defaultPackageTypeId != null) {
                p.packageType = packageTypes
                    .where((lv) => lv.id == picked.defaultPackageTypeId)
                    .firstOrNull;
              }
            });
          },
        ),
        Positioned(
          right: 34,
          top: 0,
          bottom: 0,
          child: Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _enterCustomPart(p),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.edit_outlined,
                  size: 16,
                  color: AppColors.slate,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _enterCustomPart(_PartLineForm p) async {
    final ctrl = TextEditingController(text: p.partDescription.text);
    final result = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('Custom Part Description'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Type a part description',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Use'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      setState(() => p.partDescription.text = result);
    }
  }

  Widget _partBlock(_InvoiceForm inv, int j, List<LookupValue> packageTypes) {
    final p = inv.parts[j];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Glass.tile,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Part ${j + 1}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.slate,
                  fontSize: AppType.small,
                ),
              ),
              const Spacer(),
              if (inv.parts.length > 1)
                IconButton(
                  tooltip: 'Remove part',
                  icon: const Icon(
                    Icons.close_outlined,
                    size: 20,
                    color: AppColors.slate,
                  ),
                  onPressed: () => setState(() {
                    inv.parts[j].dispose();
                    inv.parts.removeAt(j);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _grid(3, [
            LabeledField(
              label: 'Part Description',
              child: _partDescriptionField(p, packageTypes),
            ),
            LabeledField(
              label: 'Nature of Goods',
              child: TextFormField(controller: p.nature),
            ),
            LabeledField(
              label: 'Package Type',
              child: _lookupDropdown(
                value: p.packageType,
                options: packageTypes,
                onChanged: (v) => setState(() => p.packageType = v),
              ),
            ),
            LabeledField(
              label: 'No of Packages',
              child: TextFormField(
                controller: p.packages,
                keyboardType: TextInputType.number,
              ),
            ),
            LabeledField(
              label: 'Quantity',
              child: TextFormField(
                controller: p.quantity,
                keyboardType: TextInputType.number,
              ),
            ),
            LabeledField(
              label: 'Weight (kg)',
              child: TextFormField(
                controller: p.weight,
                keyboardType: TextInputType.number,
              ),
            ),
            LabeledField(
              label: 'Chargeable Wt (kg)',
              child: TextFormField(
                controller: p.chargeableWeight,
                keyboardType: TextInputType.number,
              ),
            ),
            LabeledField(
              label: 'Gross Value',
              child: TextFormField(
                controller: p.value,
                keyboardType: TextInputType.number,
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _attachmentsCard() {
    final hasAny = _existingAttachments.isNotEmpty || _newFiles.isNotEmpty;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.attach_file_outlined,
            title: 'Invoice Attachments',
            trailing: AppButton(
              label: 'Upload',
              icon: Icons.upload_file_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: _pickInvoices,
            ),
          ),
          if (!hasAny)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              decoration: BoxDecoration(
                color: Glass.tile,
                border: Border.all(color: AppColors.line),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.cloud_upload_outlined,
                    color: AppColors.slate,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'PDF, JPG, PNG or Excel. Files upload to the server when you save.',
                      style: TextStyle(
                        color: AppColors.slate,
                        fontSize: AppType.small,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (final a in _existingAttachments)
                  _fileRow(
                    title: a.name,
                    subtitle: '${a.sizeLabel} · uploaded',
                    onView: () => _viewExisting(a),
                    onRemove: () => _removeExistingAttachment(a),
                  ),
                for (final f in _newFiles)
                  _fileRow(
                    title: f.name,
                    subtitle:
                        '${(f.size / 1024).toStringAsFixed(1)} KB · pending upload',
                    onView: f.bytes != null ? () => _viewPicked(f) : null,
                    onRemove: () => setState(() => _newFiles.remove(f)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _fileRow({
    required String title,
    required String subtitle,
    VoidCallback? onView,
    required VoidCallback onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 20,
            color: AppColors.plum,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.body,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.slate,
                    fontSize: AppType.small,
                  ),
                ),
              ],
            ),
          ),
          if (onView != null)
            IconButton(
              tooltip: 'View',
              icon: const Icon(
                Icons.visibility_outlined,
                size: 20,
                color: AppColors.plum,
              ),
              onPressed: onView,
            ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(
              Icons.close_outlined,
              size: 20,
              color: AppColors.slate,
            ),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }

  Widget _autoFillStrip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.plum.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.auto_awesome_outlined,
            size: 16,
            color: AppColors.plum,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.plum,
                fontSize: AppType.small,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _grid(int cols, List<Widget> children) {
    return LayoutBuilder(
      builder: (context, c) {
        // A wide card fits more fields per row (each at least ~260 px, at
        // most 4), so short fields like weight or packages don't stretch to
        // 800 px on a big monitor.
        final fit = (c.maxWidth / 260).floor().clamp(1, 4);
        final most = c.maxWidth >= 700
            ? (fit > cols ? fit : cols)
            : (c.maxWidth >= 480 ? 2 : 1);
        // Fewer fields than columns: they share the row, no empty column.
        final actualCols = children.length < most
            ? children.length.clamp(1, most)
            : most;
        const spacing = AppSpacing.md;
        return Wrap(
          spacing: spacing,
          runSpacing: 16,
          children: [
            for (final child in children)
              SizedBox(
                width: (c.maxWidth - spacing * (actualCols - 1)) / actualCols,
                child: child,
              ),
          ],
        );
      },
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    bool emphasis = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.slate,
                fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
                fontSize: AppType.body,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: color ?? AppColors.ink,
              fontWeight: emphasis ? FontWeight.w800 : FontWeight.w700,
              fontSize: AppType.body,
            ),
          ),
        ],
      ),
    );
  }
}

/// "You have an unsaved LR" offer at the top of Create LR.
class _DraftBanner extends StatelessWidget {
  final DateTime savedAt;
  final bool restoring;
  final VoidCallback onRestore;
  final VoidCallback onDiscard;
  const _DraftBanner({
    required this.savedAt,
    required this.restoring,
    required this.onRestore,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.orange.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        spacing: 16,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.restore_outlined, color: AppColors.plum),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'You have an LR you did not save, from ${formatDateTime(savedAt)}.',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: onDiscard, child: const Text('Discard')),
              const SizedBox(width: 4),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.plum),
                onPressed: restoring ? null : onRestore,
                child: Text(restoring ? 'Restoring…' : 'Restore it'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
