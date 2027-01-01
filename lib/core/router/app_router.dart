import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/accounts/providers/accounts_providers.dart';
import '../../features/accounts/screens/accounts_screen.dart';
import '../../features/admin/screens/admin_screen.dart';
import '../../features/admin/screens/audit_screen.dart';
import '../../features/admin/screens/capacity_options_screen.dart';
import '../../features/admin/screens/vehicle_types_screen.dart';
import '../../features/admin/screens/invoice_settings_screen.dart';
import '../../features/admin/screens/lr_format_screen.dart';
import '../../features/admin/screens/numbering_screen.dart';
import '../../features/admin/screens/regions_screen.dart';
import '../../features/admin/screens/settings_screen.dart';
import '../../features/admin/screens/users_screen.dart';
import '../../features/admin/screens/whatsapp_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/screens/change_password_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/profile_screen.dart';
import '../../features/dashboard/screens/dashboard_screen.dart';
import '../../features/ewb/screens/ewb_screen.dart';
import '../../features/invoices/screens/create_invoice_screen.dart';
import '../../features/invoices/screens/invoices_screen.dart';
import '../../features/quotations/screens/quotation_editor_screen.dart';
import '../../features/quotations/screens/quotations_screen.dart';
import '../../features/lr/screens/create_lr_screen.dart';
import '../../features/lr/screens/lr_detail_screen.dart';
import '../../features/lr/screens/lr_list_screen.dart';
import '../../features/lr/screens/print_lr_screen.dart';
import '../../features/masters/screens/consignees_screen.dart';
import '../../features/masters/screens/consignors_screen.dart';
import '../../features/masters/screens/drivers_screen.dart';
import '../../features/masters/screens/parties_screen.dart';
import '../../features/masters/screens/part_descriptions_screen.dart';
import '../../features/masters/screens/routes_screen.dart';
import '../../features/masters/screens/transporters_screen.dart';
import '../../features/masters/screens/vehicles_screen.dart';
import '../../features/admin/providers/capacity_options_provider.dart';
import '../../features/admin/providers/vehicle_types_provider.dart';
import '../../features/admin/providers/system_config_provider.dart';
import '../../features/admin/providers/users_provider.dart';
import '../../features/lr/providers/lr_pages_provider.dart';
import '../../features/reports/providers/reports_providers.dart';
import '../../features/masters/providers/master_providers.dart';
import '../../features/masters/providers/part_descriptions_provider.dart';
import '../../features/reports/screens/reports_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/tracking/screens/live_tracking_screen.dart';
import '../../features/tracking/screens/lr_tracking_screen.dart';
import '../../features/vehicle_bank/screens/vehicle_bank_screen.dart';
import '../../features/warehouse/screens/warehouse_screen.dart';
import '../../shared/models/user.dart';
import '../../shared/widgets/refresh_gate.dart';
import '../telemetry/telemetry.dart';
import '../theme/glass.dart';

// Each top-level nav destination gets its own branch so its widget tree is
// mounted once, on first visit, and preserved forever after. Switching
// branches is an IndexedStack visibility swap — no rebuild, no re-fetch, no
// route transition — which is what makes sidebar taps feel instant.
//
// Sub-routes (LR detail, Create LR, admin sub-pages) stack on top of their
// branch's Navigator, so back-nav stays within the branch and the branch
// remembers where the user was when they left it.

/// Pageless [NoTransitionPage] helper — shell branches never animate.
Page<void> _noAnim(GoRouterState state, Widget child) =>
    NoTransitionPage(key: state.pageKey, child: child);

/// Reports each screen the router shows to usage analytics (by route
/// pattern; see Telemetry.screen). The listener goes with the router instance
/// it was added to.
GoRouter _withScreenViews(Ref ref, GoRouter router) {
  if (!Telemetry.enabled) return router;
  // The delegate, not the route-information provider: it also hears the
  // location changes a redirect makes (splash or sign-in landing on the
  // dashboard), which the provider does not report.
  void report() {
    try {
      Telemetry.screen(
        router.routerDelegate.currentConfiguration.uri.toString(),
      );
    } catch (_) {
      // No configuration yet; the next change reports.
    }
  }

  router.routerDelegate.addListener(report);
  ref.onDispose(() => router.routerDelegate.removeListener(report));
  // The listener only hears changes: report the starting screen too.
  WidgetsBinding.instance.addPostFrameCallback((_) => report());
  return router;
}

final routerProvider = Provider<GoRouter>((ref) {
  // Do NOT ref.watch(authProvider) here — it would rebuild the whole GoRouter
  // on every auth state change (including loading true/false and error
  // set/clear), which remounts the current route and wipes any in-progress
  // form state (e.g. the login username + password disappear the moment you
  // press Sign In). The redirect callback reads fresh auth state via
  // ref.read on every invocation, and _AuthListenable pokes GoRouter to
  // re-run the redirect whenever it actually matters (auth transition or
  // splash-init finishing).
  final router = GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loc = state.matchedLocation;

      // While restoring a saved session (e.g. after a browser refresh) wait on
      // a splash instead of bouncing to /login — and remember where to return.
      if (auth.initializing) {
        return loc == '/splash'
            ? null
            : '/splash?from=${Uri.encodeComponent(state.uri.toString())}';
      }

      final isAuthed = auth.isAuthenticated;

      // A password somebody else chose: their own first, then the app.
      if (isAuthed && auth.user!.mustChangePassword) {
        return loc == '/first-password' ? null : '/first-password';
      }
      if (isAuthed && loc == '/first-password') return '/dashboard';

      // Once auth is known, send the splash to the original page (or /login).
      if (loc == '/splash') {
        if (!isAuthed) return '/login';
        final from = state.uri.queryParameters['from'];
        if (from != null &&
            from.isNotEmpty &&
            !from.startsWith('/splash') &&
            !from.startsWith('/login')) {
          return from;
        }
        return '/dashboard';
      }

      final isPublic = loc == '/login' || loc == '/forgot-password';
      if (!isAuthed && !isPublic) return '/login';
      if (isAuthed && loc == '/login') return '/dashboard';

      // Role / permission guards for protected branches
      final user = auth.user;
      final role = user?.role;
      if (user != null && role != null) {
        if (loc.startsWith('/admin') && !role.canAdmin) return '/dashboard';
        // Region maintenance is super-admin only.
        // WhatsApp alerts: the super admin's, like regions.
        if (loc.startsWith('/admin/whatsapp') && !role.canManageRegions) {
          return '/admin';
        }
        if (loc.startsWith('/admin/regions') && !role.canManageRegions) {
          return '/dashboard';
        }
        // The invoice letterhead carries the company's bank account number, so
        // PUT /invoices/settings is ADMIN_ACCESS / SUPERADMIN_ACCESS only —
        // narrower than the coarse /admin role gate above, and permission-based
        // rather than role-based.
        if (loc.startsWith('/admin/invoice-settings') &&
            !user.canManageInvoiceSettings) {
          return '/dashboard';
        }
        if (loc.startsWith('/masters/') &&
            !(role.canMasters || role.canReports)) {
          return '/dashboard';
        }
        // LR create/edit honour per-user permission overrides.
        if (loc == '/lrs/new' && !user.canCreateLr) return '/dashboard';
        if (loc.endsWith('/edit') && !user.canEditLr) return '/dashboard';
        // Accounts/payouts are for the accounts desk + super admins only
        // (matches nav gating) — operators and regional admins are redirected.
        if (loc == '/accounts' && !user.canViewAccounts) {
          return '/dashboard';
        }
        // Invoices mirror the server's two tiers (routes/invoiceRoutes.js):
        // the module needs the READ tier, issuing one needs the WRITE tier.
        // Checked in that order so a user with neither is bounced by the first
        // test rather than landing on a list they cannot read.
        if (loc.startsWith('/invoices') && !user.canViewInvoices) {
          return '/dashboard';
        }
        if (loc == '/invoices/new' && !user.canManageInvoices) {
          return '/dashboard';
        }
        if (loc.startsWith('/quotations') && !user.canManageQuotations) {
          return '/dashboard';
        }
        // Vehicle Bank is invisible in the sidebar without the permission, but
        // the URL is still typeable, so guard it here too and send the user to
        // the same place every other denial does. The server (its router-level
        // perm.require) is the enforcement point; this only avoids a screen
        // that would render nothing but 403 errors.
        if (loc.startsWith('/vehicle-bank') && !user.canViewVehicleBank) {
          return '/dashboard';
        }
      }
      return null;
    },
    refreshListenable: _AuthListenable(ref),
    routes: [
      // Where the Home button of the "Page Not Found" screen goes.
      GoRoute(path: '/', redirect: (_, _) => '/dashboard'),
      GoRoute(
        path: '/splash',
        builder: (context, state) => const AmbientBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(child: CircularProgressIndicator()),
          ),
        ),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/first-password',
        builder: (context, state) =>
            const AmbientBackground(child: ChangePasswordScreen(first: true)),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          // 1 — Dashboard
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) => Future.wait([
                      ref.read(dashboardSummaryProvider.future),
                      ref.read(recentLrsProvider.future),
                    ]),
                    child: const DashboardScreen(),
                  ),
                ),
              ),
            ],
          ),
          // Live Tracking (SIM/GPS) — fleet map + per-LR trail. Additive branch.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/tracking',
                pageBuilder: (context, state) =>
                    _noAnim(state, const LiveTrackingScreen()),
                routes: [
                  GoRoute(
                    path: 'lr/:id',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      LrTrackingScreen(id: state.pathParameters['id']!),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // 2 — Lorry Receipts (+ create / detail / edit / print)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/lrs',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(lrPagesProvider.notifier).refresh(),
                    child: const LrListScreen(),
                  ),
                ),
                routes: [
                  GoRoute(
                    path: 'new',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const CreateLrScreen()),
                  ),
                  GoRoute(
                    path: ':id',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      LrDetailScreen(
                        id: state.pathParameters['id']!,
                        from: state.uri.queryParameters['from'],
                      ),
                    ),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        pageBuilder: (context, state) => _noAnim(
                          state,
                          CreateLrScreen(editId: state.pathParameters['id']!),
                        ),
                      ),
                      GoRoute(
                        path: 'print',
                        pageBuilder: (context, state) => _noAnim(
                          state,
                          PrintLrScreen(id: state.pathParameters['id']!),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          // 3 — E-Way Bills
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ewb',
                pageBuilder: (context, state) =>
                    _noAnim(state, const EwbScreen()),
              ),
            ],
          ),
          // 4 — Warehouse
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/warehouse',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  const RefreshGate(
                    onEnter: WarehouseScreen.refresh,
                    child: WarehouseScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 5 — Parties (includes the merged legacy consignors / consignees
          // paths — kept as siblings so bookmarks work).
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/parties',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(partiesProvider.notifier).refreshIfStale(),
                    loadingFlag: partiesLoadingProvider,
                    child: const PartiesScreen(),
                  ),
                ),
              ),
              GoRoute(
                path: '/masters/customers',
                redirect: (context, state) => '/masters/parties',
              ),
              GoRoute(
                path: '/masters/consignors',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(consignorsProvider.notifier).refreshIfStale(),
                    loadingFlag: consignorsLoadingProvider,
                    child: const ConsignorsScreen(),
                  ),
                ),
              ),
              GoRoute(
                path: '/masters/consignees',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(consigneesProvider.notifier).refreshIfStale(),
                    loadingFlag: consigneesLoadingProvider,
                    child: const ConsigneesScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 6 — Vehicles
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/vehicles',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    // Drivers + transporters feed the vehicle form's pickers;
                    // the vehicles list drives this screen's loading flag, so
                    // its refresh is the one awaited.
                    onEnter: (ref) {
                      ref.read(driversProvider.notifier).refreshIfStale();
                      ref.read(transportersProvider.notifier).refreshIfStale();
                      return ref
                          .read(vehiclesProvider.notifier)
                          .refreshIfStale();
                    },
                    loadingFlag: vehiclesLoadingProvider,
                    child: const VehiclesScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 7 — Drivers
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/drivers',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(driversProvider.notifier).refreshIfStale(),
                    loadingFlag: driversLoadingProvider,
                    child: const DriversScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 8 — Transporters
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/transporters',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) => ref
                        .read(transportersProvider.notifier)
                        .refreshIfStale(),
                    loadingFlag: transportersLoadingProvider,
                    child: const TransportersScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 9 — Routes
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/routes',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(routesProvider.notifier).refreshIfStale(),
                    loadingFlag: routesLoadingProvider,
                    child: const RoutesScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 10 — Part Descriptions
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/masters/part-descriptions',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(partDescriptionsProvider.notifier).refresh(),
                    loadingFlag: partDescriptionsLoadingProvider,
                    child: const PartDescriptionsScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 11 — Reports
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                pageBuilder: (context, state) =>
                    _noAnim(state, const ReportsScreen()),
              ),
            ],
          ),
          // 12 — Accounts & Billing
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/accounts',
                pageBuilder: (context, state) => _noAnim(
                  state,
                  RefreshGate(
                    onEnter: (ref) =>
                        ref.read(accountsPagesProvider.notifier).refresh(),
                    child: const AccountsScreen(),
                  ),
                ),
              ),
            ],
          ),
          // 13 — Invoices (+ create). The list and its filters live in
          // autoDispose FutureProviders that fetch themselves, so this branch
          // needs no RefreshGate — re-entering it re-reads whatever the
          // providers hold and the screens render their own loading state.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/invoices',
                pageBuilder: (context, state) =>
                    _noAnim(state, const InvoicesScreen()),
                routes: [
                  GoRoute(
                    path: 'new',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const CreateInvoiceScreen()),
                  ),
                ],
              ),
            ],
          ),
          // Customer quotations (migration 305): list, new, edit.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/quotations',
                pageBuilder: (context, state) =>
                    _noAnim(state, const QuotationsScreen()),
                routes: [
                  GoRoute(
                    path: 'new',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const QuotationEditorScreen()),
                  ),
                  GoRoute(
                    path: ':id',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      QuotationEditorScreen(
                        key: ValueKey(state.pathParameters['id']),
                        id: state.pathParameters['id'],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Vehicle Bank — read-only cross-master directory. Additive branch,
          // and it needs no RefreshGate: the rows live in an autoDispose
          // FutureProvider family that fetches on first watch and re-fetches on
          // re-entry, and the screen renders its own loading / empty / error
          // states. The filter provider is deliberately NOT autoDispose, so a
          // user's filters survive leaving the branch and coming back.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/vehicle-bank',
                pageBuilder: (context, state) =>
                    _noAnim(state, const VehicleBankScreen()),
              ),
            ],
          ),
          // 14 — Admin (+ users, regions, numbering, lr-format, capacity,
          // invoice-settings, audit, settings sub-routes)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin',
                pageBuilder: (context, state) =>
                    _noAnim(state, const AdminScreen()),
                routes: [
                  GoRoute(
                    path: 'users',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) =>
                            ref.read(usersProvider.notifier).refresh(),
                        loadingFlag: usersLoadingProvider,
                        child: const UsersAdminScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'regions',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) =>
                            ref.read(regionsProvider.notifier).refresh(),
                        loadingFlag: regionsLoadingProvider,
                        child: const RegionsScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'numbering',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) =>
                            ref.read(systemConfigProvider.notifier).refresh(),
                        child: const NumberingScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'lr-format',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) =>
                            ref.read(systemConfigProvider.notifier).refresh(),
                        child: const LrFormatScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'vehicle-capacity',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) => ref
                            .read(capacityOptionsProvider.notifier)
                            .refresh(),
                        loadingFlag: capacityOptionsLoadingProvider,
                        child: const CapacityOptionsScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'vehicle-types',
                    pageBuilder: (context, state) => _noAnim(
                      state,
                      RefreshGate(
                        onEnter: (ref) =>
                            ref.read(vehicleTypesProvider.notifier).refresh(),
                        loadingFlag: vehicleTypesLoadingProvider,
                        child: const VehicleTypesScreen(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: 'invoice-settings',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const InvoiceSettingsScreen()),
                  ),
                  GoRoute(
                    path: 'audit',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const AuditScreen()),
                  ),
                  GoRoute(
                    path: 'settings',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const SettingsScreen()),
                  ),
                  GoRoute(
                    path: 'whatsapp',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const WhatsappScreen()),
                  ),
                ],
              ),
            ],
          ),
          // 15 — Profile (+ change-password sub-route)
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                pageBuilder: (context, state) =>
                    _noAnim(state, const ProfileScreen()),
                routes: [
                  GoRoute(
                    path: 'change-password',
                    pageBuilder: (context, state) =>
                        _noAnim(state, const ChangePasswordScreen()),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  return _withScreenViews(ref, router);
});

class _AuthListenable extends ChangeNotifier {
  _AuthListenable(this._ref) {
    _ref.listen(authProvider, (prev, next) {
      // Trigger a redirect re-run on the two transitions that actually change
      // routing: sign-in / sign-out (isAuthenticated flip) and bootstrap
      // finishing (initializing flip → move off /splash). Loading and error
      // changes are intentionally ignored so the login form is never remounted
      // mid-submit.
      if (prev?.isAuthenticated != next.isAuthenticated ||
          prev?.initializing != next.initializing) {
        notifyListeners();
      }
    });
  }
  final Ref _ref;
}
