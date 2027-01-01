import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/nav_items.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/leave_guard.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// The pages a phone user opens most, in the order they sit on the bar.
const phoneBarIds = ['dashboard', 'lrs', 'create', 'tracking'];

/// Short labels: the bar has room for about one word each.
const _shortLabel = {
  'dashboard': 'Home',
  'lrs': 'LRs',
  'create': 'Create',
  'tracking': 'Tracking',
};

/// The [phoneBarIds] items this user may open.
List<NavItem> phoneBarItems(bool Function(NavItem) canAccess) => [
  for (final id in phoneBarIds)
    for (final s in AppNav.sections)
      for (final i in s.items)
        if (i.id == id && canAccess(i)) i,
];

/// Bottom bar on phones: the main pages one tap away, and "More" for the
/// full menu (masters, accounts, admin).
class PhoneNavBar extends ConsumerWidget {
  final String location;
  const PhoneNavBar({super.key, required this.location});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const SizedBox.shrink();
    final items = phoneBarItems((i) => i.canAccess(user));

    // The page open now, among every menu page, so /parties lights up
    // nothing here rather than a wrong tab; then "More" is shown selected.
    final all = [
      for (final s in AppNav.sections)
        for (final i in s.items)
          if (i.canAccess(user)) i.path,
    ];
    final active = activeNavPath(location, all);
    final index = items.indexWhere((i) => i.path == active);

    return NavigationBarTheme(
      data: NavigationBarThemeData(
        height: 64,
        backgroundColor: Glass.card,
        indicatorColor: AppColors.plum.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: AppType.small,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: s.contains(WidgetState.selected)
                ? AppColors.plum
                : AppColors.slate,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected)
                ? AppColors.plum
                : AppColors.slate,
          ),
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Glass.line)),
        ),
        child: NavigationBar(
          selectedIndex: index < 0 ? items.length : index,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) async {
            if (i == items.length) {
              Scaffold.maybeOf(context)?.openDrawer();
              return;
            }
            // A half-filled form asks before it is dropped.
            if (!await mayLeave(ref)) return;
            if (context.mounted) context.go(items[i].path);
          },
          destinations: [
            for (final i in items)
              NavigationDestination(
                icon: Icon(i.icon),
                selectedIcon: Icon(i.activeIcon ?? i.icon),
                label: _shortLabel[i.id] ?? i.label,
                tooltip: i.label,
              ),
            const NavigationDestination(
              icon: Icon(Icons.menu),
              label: 'More',
              tooltip: 'All pages',
            ),
          ],
        ),
      ),
    );
  }
}
