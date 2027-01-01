enum UserRole { superAdmin, admin, operator, accounts }

extension UserRoleX on UserRole {
  String get label => switch (this) {
    UserRole.superAdmin => 'Super Admin',
    UserRole.admin => 'Admin',
    UserRole.operator => 'Operator',
    UserRole.accounts => 'Accounts',
  };

  String get code => switch (this) {
    UserRole.superAdmin => 'SUPER_ADMIN',
    UserRole.admin => 'ADMIN',
    UserRole.operator => 'OPERATOR',
    UserRole.accounts => 'ACCOUNTS',
  };

  bool get isSuperAdmin => this == UserRole.superAdmin;

  // Coarse role gates used for navigation / routing. Fine-grained feature
  // access (which masters, LR create/edit/delete, ...) is permission-based —
  // see AppUser.can* getters, which honour per-user overrides.
  bool get canCreate => this != UserRole.accounts;
  bool get canEdit => this != UserRole.accounts;
  bool get canDelete => this == UserRole.admin || this == UserRole.superAdmin;
  bool get canReports => true;
  bool get canMasters => this != UserRole.accounts;
  bool get canAdmin => this == UserRole.admin || this == UserRole.superAdmin;
  bool get canManageRegions => this == UserRole.superAdmin;
}

class AppUser {
  final String id;
  final String username;
  final String password;
  final UserRole role;
  final String name;
  final String email;
  final String? mobile;
  final String roleId;
  final String? regionId;
  final String? regionName;

  /// The organisation (tenant) code, from the nested `tenant` object that
  /// /auth/login and /auth/me return. Null where the payload has none (the
  /// admin user list).
  final String? tenantCode;
  final bool active;
  final int version;
  final List<String> permissions;

  /// They signed in with a password that someone else set for them, and have
  /// to choose their own before anything else.
  final bool mustChangePassword;

  const AppUser({
    this.id = '',
    required this.username,
    this.password = '',
    required this.role,
    required this.name,
    this.email = '',
    this.mobile,
    this.roleId = '',
    this.regionId,
    this.regionName,
    this.tenantCode,
    this.active = true,
    this.version = 0,
    this.permissions = const [],
    this.mustChangePassword = false,
  });

  bool get isSuperAdmin => role == UserRole.superAdmin;
  bool get isOperator => role == UserRole.operator;

  /// True if the user holds [permission] in their effective set (role defaults
  /// ± per-user overrides, as computed by the backend). Strict membership —
  /// an empty set grants nothing.
  bool can(String permission) => permissions.contains(permission);

  // ---- Fine-grained feature access (per-user, backend-enforced) ----
  // Admin / super-admin override — mirrors the backend's ADMIN_ACCESS /
  // SUPERADMIN_ACCESS guards. Without it a super admin (who holds
  // SUPERADMIN_ACCESS but not the granular LR_EDIT / LR_DELETE toggles) saw no
  // edit/delete button even though the API allows the action.
  bool get _lrAdminAccess => can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS');
  bool get canCreateLr => can('LR_CREATE');
  bool get canEditLr => can('LR_EDIT') || _lrAdminAccess;
  bool get canDeleteLr => can('LR_DELETE') || _lrAdminAccess;
  bool get canViewReports => can('REPORTS_VIEW');

  /// Whether GET /reports/mis.xlsx will answer for this user. Mirrors the
  /// server gate exactly — perm.require(['LR_PAYMENT','ADMIN_ACCESS',
  /// 'SUPERADMIN_ACCESS']) — which is a plain "any of these codes" test with
  /// no super-admin bypass. Keep the two in step: a looser test here shows a
  /// button that 403s, a stricter one hides an export the user is entitled to.
  bool get canDownloadMisXlsx =>
      // reportRoutes.js applies router.use(perm.require(['REPORTS_VIEW',
      // 'ADMIN_ACCESS'])) to every report route BEFORE the per-route gate, so
      // the effective server gate is the AND of the two. Mirroring only the
      // second half would offer the download to a caller the router still 403s.
      (can('REPORTS_VIEW') || can('ADMIN_ACCESS')) &&
      (can('LR_PAYMENT') || can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS'));

  // ---- Invoicing (authority: routes/invoiceRoutes.js) ----
  // The invoice router declares exactly two tiers and applies them per route,
  // with admin / super-admin accepted for both so an admin is never locked out
  // of a module they own:
  //   READ  = ['INVOICE_VIEW',   'ADMIN_ACCESS', 'SUPERADMIN_ACCESS']
  //   WRITE = ['INVOICE_MANAGE', 'ADMIN_ACCESS', 'SUPERADMIN_ACCESS']
  // Mirrored literally, code for code: a looser test here offers a button that
  // 403s, a stricter one hides a screen the user is entitled to.

  /// May open the invoices module — GET /invoices, /invoices/:id,
  /// /invoices/:id.pdf, /invoices/billable-lrs and GET /invoices/settings all
  /// sit on the READ tier in routes/invoiceRoutes.js.
  bool get canViewInvoices =>
      can('INVOICE_VIEW') || can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS');

  /// May issue and cancel invoices — POST /invoices and
  /// POST /invoices/:id/cancel, the WRITE tier in routes/invoiceRoutes.js.
  bool get canManageInvoices =>
      can('INVOICE_MANAGE') || can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS');

  /// May make customer quotations — the /quotations gate in
  /// routes/quotationRoutes.js (migration 305).
  bool get canManageQuotations =>
      can('QUOTATION_MANAGE') ||
      can('ADMIN_ACCESS') ||
      can('SUPERADMIN_ACCESS');

  /// May WRITE the invoice letterhead settings. Deliberately narrower than
  /// [canManageInvoices]: routes/invoiceRoutes.js gates PUT /invoices/settings
  /// on ['ADMIN_ACCESS', 'SUPERADMIN_ACCESS'] alone, because that row carries
  /// the company's bank account number — billing a customer is not the same
  /// right as re-pointing where that customer pays. Reading the settings needs
  /// only [canViewInvoices].
  bool get canManageInvoiceSettings =>
      can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS');

  /// May open the Vehicle Bank directory — GET /vehicle-bank and
  /// /vehicle-bank/export.xlsx. Authority is routes/vehicleBankRoutes.js, which
  /// applies perm.require(['VEHICLE_BANK_VIEW','ADMIN_ACCESS',
  /// 'SUPERADMIN_ACCESS']) at the router, so both endpoints answer to exactly
  /// this set. Mirrored code for code: a looser test here shows a sidebar
  /// entry that 403s on tap, a stricter one hides a directory the user is
  /// entitled to.
  bool get canViewVehicleBank =>
      can('VEHICLE_BANK_VIEW') ||
      can('ADMIN_ACCESS') ||
      can('SUPERADMIN_ACCESS');

  /// May start SIM tracking for an LR — POST /tracking/lr/:id/start. Authority
  /// is routes/trackingRoutes.js, which applies
  /// perm.require(['TRACKING_START','ADMIN_ACCESS','SUPERADMIN_ACCESS']).
  ///
  /// Only the START is gated this tightly; reading the map, rechecking consent
  /// and sharing the live link all answer to LR_VIEW. Starting a trip consumes
  /// the driver's phone — one SIM carries one trip at a time, so a start can
  /// take tracking away from another LR — which is why it is handed out per
  /// user rather than assumed for a role.
  ///
  /// Mirrored code for code: looser here shows a button that 403s on tap,
  /// stricter hides an action the user is entitled to.
  bool get canStartTracking =>
      can('TRACKING_START') || can('ADMIN_ACCESS') || can('SUPERADMIN_ACCESS');

  /// Create LR's "Enter manually" (migration 218). Mirrors the server gate on
  /// POST /lrs and GET /lrs/number-check: LR_MANUAL_NUMBER, which only the
  /// super admin grants, or being the super admin. ADMIN_ACCESS is NOT enough.
  bool get canEnterManualLrNumber =>
      can('LR_MANUAL_NUMBER') || can('SUPERADMIN_ACCESS');

  /// Edit an LR that was already sent to Accounts for payment: the super admin
  /// alone — the server answers LR_EDIT_LOCKED to anyone else (Accounts still
  /// record the advance and billing dates from the Accounts screen). Before it
  /// is sent, [canEditLr] is enough.
  bool get canEditLrDetails => isSuperAdmin || can('SUPERADMIN_ACCESS');

  /// Two-point delivery on Create LR (migration 222), granted by the super
  /// admin alone. Mirrors the server gate on POST /lrs.
  bool get canTwoPointDelivery =>
      can('LR_TWO_POINT_DELIVERY') || can('SUPERADMIN_ACCESS');

  /// Detention / express charges, on Create LR or with the balance POD
  /// (migration 222), granted by the super admin alone.
  bool get canAddExtraCharges =>
      can('LR_EXTRA_CHARGES') || can('SUPERADMIN_ACCESS');

  // ---- Visibility of sensitive money fields (migration 072) ----
  // Three server-side visibility perms gate WHICH money fields a user may see
  // on LRs and Routes. The backend redacts (null) the matching fields in every
  // response (list, detail, print, MIS, reports, route master) and strips them
  // from writes; these getters mirror that so the UI hides the same cells /
  // inputs / columns. An ADMIN_ACCESS / SUPERADMIN_ACCESS user keeps full
  // visibility by default (mirrors canEditLr / canDeleteLr); a super admin
  // revokes ADMIN_ACCESS + the visibility perm to restrict a specific admin.
  bool get canViewVistarMargin => can('VIEW_VISTAR_MARGIN') || _lrAdminAccess;
  bool get canViewTransporterRate =>
      can('VIEW_TRANSPORTER_RATE') || _lrAdminAccess;

  /// Customer-side rate (route customer rate + LR billing no/date). Formerly a
  /// role gate (operators hidden); now backed by the VIEW_CUSTOMER_RATE perm,
  /// which migration 072 grants to every role by default.
  bool get canViewCustomerRate => can('VIEW_CUSTOMER_RATE') || _lrAdminAccess;

  /// Operators must not see any monetary/amount figures (freight, margin,
  /// advances, balances) in reports. Everyone else may. This is an independent
  /// coarse gate that layers ON TOP OF the per-field visibility perms above.
  bool get canViewAmounts => role != UserRole.operator;

  /// The Accounts & Billing screen and the MIS export expose financial / margin
  /// data, so they're limited to the accounts desk and super admins — regional
  /// admins and operators don't get access.
  bool get canViewAccounts =>
      role == UserRole.accounts || role == UserRole.superAdmin;

  // Master management: the granular per-master permission OR the coarse
  // MASTERS_MANAGE umbrella — so this works whether the backend is the new
  // per-master scheme or the older umbrella-only one (keeps admins working
  // even if the frontend is deployed ahead of the backend).
  bool _canMaster(String code) => can(code) || can('MASTERS_MANAGE');
  bool get canManageConsignors => _canMaster('MASTER_CONSIGNOR_MANAGE');
  bool get canManageParties => _canMaster('MASTER_CONSIGNOR_MANAGE');
  bool get canManageCustomers => _canMaster('MASTER_CUSTOMER_MANAGE');
  bool get canManageConsignees => _canMaster('MASTER_CONSIGNEE_MANAGE');
  bool get canManageVehicles => _canMaster('MASTER_VEHICLE_MANAGE');
  bool get canManageDrivers => _canMaster('MASTER_DRIVER_MANAGE');
  bool get canManageTransporters => _canMaster('MASTER_TRANSPORTER_MANAGE');
  bool get canManageRoutes => _canMaster('MASTER_ROUTE_MANAGE');
  bool get canManagePartDescriptions =>
      _canMaster('MASTER_PART_DESCRIPTION_MANAGE');

  /// Can reach the admin surface (users, regions, system config).
  bool get canAdmin => role.canAdmin;

  /// Super-admin only: maintain the region list, manage all regions' users.
  bool get canManageRegions => role.canManageRegions;

  static UserRole roleFromCode(String raw) {
    switch (raw.toUpperCase()) {
      case 'SUPER_ADMIN':
      case 'SUPERADMIN':
        return UserRole.superAdmin;
      case 'ADMIN':
        return UserRole.admin;
      case 'ACCOUNTS':
        return UserRole.accounts;
      case 'OPERATOR':
      default:
        return UserRole.operator;
    }
  }

  factory AppUser.fromJson(Map<String, dynamic> json) {
    // Backend may return role as a flat string ("ADMIN") or an object
    // ({code: "ADMIN", name: "Admin"}). Accept both.
    final dynamic roleField = json['role'];
    String roleStr;
    String roleId = (json['role_id'] as String?) ?? '';
    if (roleField is String) {
      roleStr = roleField;
    } else if (roleField is Map) {
      roleStr = (roleField['code'] ?? roleField['name'] ?? 'operator')
          .toString();
      roleId = (roleField['id'] as String?) ?? roleId;
    } else {
      roleStr = 'operator';
    }
    final role = roleFromCode(roleStr);

    // Region may arrive as a nested object and/or a flat region_id.
    String? regionId = json['region_id'] as String?;
    String? regionName;
    final dynamic regionField = json['region'];
    if (regionField is Map) {
      regionId = (regionField['id'] as String?) ?? regionId;
      regionName = regionField['name'] as String?;
    }

    final dynamic tenantField = json['tenant'];
    final tenantCode = tenantField is Map
        ? tenantField['code']?.toString()
        : null;

    return AppUser(
      id: (json['id'] as String?) ?? '',
      username: json['username'] as String,
      password: '',
      role: role,
      name: (json['name'] as String?) ?? (json['username'] as String),
      email: (json['email'] as String?) ?? '',
      mobile: json['mobile'] as String?,
      roleId: roleId,
      regionId: regionId,
      regionName: regionName,
      tenantCode: tenantCode,
      active: (json['active'] as bool?) ?? true,
      version: (json['version'] as num?)?.toInt() ?? 0,
      permissions: ((json['permissions'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      mustChangePassword: json['force_password_change'] == true,
    );
  }
}
