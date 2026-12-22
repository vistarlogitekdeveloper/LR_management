import 'package:flutter/material.dart';

import '../../shared/models/user.dart';

class NavItem {
  final String id;
  final String label;
  final IconData icon;

  /// The filled version, shown only while this item's page is open.
  final IconData? activeIcon;
  final String path;
  final bool Function(AppUser user) canAccess;

  const NavItem({
    required this.id,
    required this.label,
    required this.icon,
    this.activeIcon,
    required this.path,
    required this.canAccess,
  });
}

class NavSection {
  final String title;
  final List<NavItem> items;
  const NavSection({required this.title, required this.items});
}

class AppNav {
  AppNav._();

  static final sections = <NavSection>[
    NavSection(
      title: 'Operations',
      items: [
        NavItem(
          id: 'dashboard',
          label: 'Dashboard',
          icon: Icons.dashboard_outlined,
          activeIcon: Icons.dashboard,
          path: '/dashboard',
          canAccess: (_) => true,
        ),
        NavItem(
          id: 'lrs',
          label: 'Lorry Receipts',
          icon: Icons.description_outlined,
          activeIcon: Icons.description,
          path: '/lrs',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'create',
          label: 'Create LR',
          icon: Icons.add_circle_outline,
          activeIcon: Icons.add_circle,
          path: '/lrs/new',
          canAccess: (u) => u.canCreateLr,
        ),
        NavItem(
          id: 'ewb',
          label: 'E-Way Bills',
          icon: Icons.qr_code_2_outlined,
          activeIcon: Icons.qr_code_2,
          path: '/ewb',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'warehouse',
          label: 'Warehouse',
          icon: Icons.warehouse_outlined,
          activeIcon: Icons.warehouse,
          path: '/warehouse',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'tracking',
          label: 'Live Tracking',
          icon: Icons.my_location_outlined,
          activeIcon: Icons.my_location,
          path: '/tracking',
          canAccess: (_) => true,
        ),
      ],
    ),
    NavSection(
      title: 'Masters',
      items: [
        NavItem(
          id: 'parties',
          label: 'Parties',
          icon: Icons.business_outlined,
          activeIcon: Icons.business,
          path: '/masters/parties',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'vehicles',
          label: 'Vehicles',
          icon: Icons.local_shipping_outlined,
          activeIcon: Icons.local_shipping,
          path: '/masters/vehicles',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'drivers',
          label: 'Drivers',
          icon: Icons.badge_outlined,
          activeIcon: Icons.badge,
          path: '/masters/drivers',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'transporters',
          label: 'Transporters',
          icon: Icons.handshake_outlined,
          activeIcon: Icons.handshake,
          path: '/masters/transporters',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'vehicle-bank',
          label: 'Vehicle Bank',
          icon: Icons.garage_outlined,
          activeIcon: Icons.garage,
          path: '/vehicle-bank',
          // Sits with the masters it is a directory of — one row per vehicle,
          // carrying that vehicle's transporter, driver and route.
          //
          // VEHICLE_BANK_VIEW is seeded to SUPER_ADMIN only, so for every other
          // role this entry is invisible until a super admin grants the
          // permission per user. That is the intended default, not a bug: the
          // directory is a cross-master view and is opt-in by design.
          canAccess: (u) => u.canViewVehicleBank,
        ),
        NavItem(
          id: 'routes',
          label: 'Routes',
          icon: Icons.route_outlined,
          activeIcon: Icons.route,
          path: '/masters/routes',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
        NavItem(
          id: 'part-descriptions',
          label: 'Part Descriptions',
          icon: Icons.inventory_2_outlined,
          activeIcon: Icons.inventory_2,
          path: '/masters/part-descriptions',
          canAccess: (u) => u.role != UserRole.accounts,
        ),
      ],
    ),
    NavSection(
      title: 'Insights',
      items: [
        NavItem(
          id: 'reports',
          label: 'Reports',
          icon: Icons.bar_chart_outlined,
          activeIcon: Icons.bar_chart,
          path: '/reports',
          canAccess: (u) => u.canViewReports,
        ),
        NavItem(
          id: 'accounts',
          label: 'Accounts & Billing',
          icon: Icons.account_balance_wallet_outlined,
          activeIcon: Icons.account_balance_wallet,
          path: '/accounts',
          // Billing/payouts belong to the accounts desk (and super admins).
          // Operators handle dispatch; regional admins don't get billing access.
          canAccess: (u) => u.canViewAccounts,
        ),
        NavItem(
          id: 'invoices',
          label: 'Invoices',
          icon: Icons.receipt_long_outlined,
          activeIcon: Icons.receipt_long,
          path: '/invoices',
          // Permission-based, not role-based: the invoice router's READ tier is
          // INVOICE_VIEW | ADMIN_ACCESS | SUPERADMIN_ACCESS, so an accounts
          // user granted INVOICE_VIEW sees this and nobody else does.
          canAccess: (u) => u.canViewInvoices,
        ),
        NavItem(
          id: 'quotations',
          label: 'Quotations',
          icon: Icons.request_quote_outlined,
          activeIcon: Icons.request_quote,
          path: '/quotations',
          // QUOTATION_MANAGE | ADMIN_ACCESS | SUPERADMIN_ACCESS, the server's
          // gate on /quotations (migration 305).
          canAccess: (u) => u.canManageQuotations,
        ),
      ],
    ),
    NavSection(
      title: 'System',
      items: [
        NavItem(
          id: 'admin',
          label: 'Admin Panel',
          icon: Icons.shield_outlined,
          activeIcon: Icons.shield,
          path: '/admin',
          canAccess: (u) => u.canAdmin,
        ),
        NavItem(
          id: 'regions',
          label: 'Regions',
          icon: Icons.public_outlined,
          activeIcon: Icons.public,
          path: '/admin/regions',
          canAccess: (u) => u.canManageRegions,
        ),
        NavItem(
          id: 'invoice-settings',
          label: 'Invoice Settings',
          icon: Icons.receipt_outlined,
          activeIcon: Icons.receipt,
          path: '/admin/invoice-settings',
          // Needs its own entry point, not just a route: the server refuses to
          // issue any invoice until this letterhead row exists, and both the
          // invoice list and the create screen tell the admin to come here.
          // Gated on the settings tier (ADMIN_ACCESS | SUPERADMIN_ACCESS) —
          // narrower than issuing invoices, because this row holds the bank
          // account customers pay into.
          canAccess: (u) => u.canManageInvoiceSettings,
        ),
      ],
    ),
  ];
}

/// The one menu path to highlight for [location]: the longest of [paths]
/// that equals it or is a parent of it (`/lrs` for `/lrs/123`). The
/// dashboard only matches itself. Null when nothing matches.
String? activeNavPath(String location, Iterable<String> paths) {
  String? best;
  for (final p in paths) {
    final hit = p == '/dashboard'
        ? location == p
        : location == p || location.startsWith('$p/');
    if (hit && (best == null || p.length > best.length)) best = p;
  }
  return best;
}

/// Where a screen's Back button should go: [from] when it is a path inside
/// this app (starts with one `/`, no scheme), otherwise [fallback]. Screens
/// opened from elsewhere get `?from=/dashboard` and so on, so Back returns
/// the user to the page they came from instead of a fixed list.
String backPath(String? from, String fallback) {
  if (from == null || from.isEmpty) return fallback;
  if (!from.startsWith('/') || from.startsWith('//')) return fallback;
  if (from.contains('://') || from.contains('\\')) return fallback;
  return from;
}
