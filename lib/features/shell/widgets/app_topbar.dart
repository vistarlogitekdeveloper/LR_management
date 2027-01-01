import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// The page title currently shown in the shell's top bar, and which
/// [AppTopbar] put it there.
typedef ShellTitleClaim = ({Object owner, String title});

/// Set by the page on screen; read by [ShellBarTitle].
final ValueNotifier<ShellTitleClaim?> shellTitle = ValueNotifier(null);

/// Placed by the app shell while it shows its own top bar (phones and
/// tablets). Inside it, a page's [AppTopbar] puts its title in that bar
/// instead of a row of its own, so the page starts one row higher.
class ShellTitleScope extends InheritedWidget {
  const ShellTitleScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellTitleScope>() != null;

  @override
  bool updateShouldNotify(ShellTitleScope oldWidget) => false;
}

/// The shell top bar's title: the page title, or [fallback] (the logo) when
/// the page on screen has none.
class ShellBarTitle extends StatelessWidget {
  final Widget fallback;
  const ShellBarTitle({super.key, required this.fallback});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ShellTitleClaim?>(
      valueListenable: shellTitle,
      builder: (context, claim, _) => claim == null
          ? fallback
          : Text(
              claim.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.title,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.4,
              ),
            ),
    );
  }
}

class AppTopbar extends StatefulWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const AppTopbar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  State<AppTopbar> createState() => _AppTopbarState();
}

class _AppTopbarState extends State<AppTopbar> {
  bool _claimed = false;

  /// Puts this page's title in the shell bar while the page is on screen.
  /// Pages kept alive off screen (other menu branches, a list under its
  /// detail page) run with tickers off, so only the visible one claims it.
  void _syncClaim(bool visible) {
    final title = widget.title;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = shellTitle.value;
      if (visible) {
        if (current?.owner != this || current?.title != title) {
          shellTitle.value = (owner: this, title: title);
        }
        _claimed = true;
      } else if (_claimed && current?.owner == this) {
        shellTitle.value = null;
        _claimed = false;
      }
    });
  }

  @override
  void dispose() {
    if (_claimed) {
      // After the frame: the page replacing this one claims first.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (shellTitle.value?.owner == this) shellTitle.value = null;
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final subtitle = widget.subtitle;
    final actions = widget.actions;
    final inShellBar = ShellTitleScope.of(context);
    if (inShellBar) {
      _syncClaim(TickerMode.valuesOf(context).enabled);
      return _belowShellBar(subtitle, actions);
    }

    // One slim line on desktop (title, then the subtitle in grey, then the
    // actions) so the page content starts high. Phones stack a one-line
    // subtitle under a smaller title.
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < Breakpoints.phone;
    // Title + actions can't share one line on narrower viewports (e.g. with
    // devtools open) — stack the actions below the title to avoid overflow.
    // With many buttons (an LR's page) that is already so on a laptop.
    final stackActions =
        actions.isNotEmpty &&
        (width < 900 || (actions.length > 5 && width < 1440));
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: mobile ? AppType.title : AppType.display,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
        letterSpacing: -0.4,
      ),
    );
    final subtitleText = subtitle == null
        ? null
        : Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppType.body,
              color: AppColors.slate,
            ),
          );
    final Widget titleBlock = mobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleText,
              if (subtitleText != null) ...[
                const SizedBox(height: 4),
                subtitleText,
              ],
            ],
          )
        // Desktop: title and grey subtitle as one line of text, so the
        // subtitle uses all the room the title leaves and only the end is
        // cut off when space runs out.
        : Text.rich(
            TextSpan(
              text: title,
              style: titleText.style,
              children: [
                if (subtitle != null)
                  TextSpan(
                    text: '   $subtitle',
                    style: const TextStyle(
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0,
                      color: AppColors.slate,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    return Container(
      constraints: BoxConstraints(minHeight: mobile ? 56 : 72),
      padding: EdgeInsets.symmetric(horizontal: mobile ? 16 : 24, vertical: 8),
      decoration: const BoxDecoration(
        color: Glass.bar,
        border: Border(bottom: BorderSide(color: Glass.line)),
      ),
      alignment: Alignment.centerLeft,
      child: stackActions
          // Narrower screens: the actions stay beside the title when they
          // fit and drop to a second line only when they don't, so a single
          // "Create LR" button no longer costs a whole row.
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                titleBlock,
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            )
          : Row(
              children: [
                Expanded(child: titleBlock),
                for (final action in actions) ...[
                  const SizedBox(width: 8),
                  action,
                ],
              ],
            ),
    );
  }

  /// The title is in the shell's bar above; what's left is the subtitle and
  /// the actions, on one thin row when they fit. Nothing at all when the
  /// page has neither.
  Widget _belowShellBar(String? subtitle, List<Widget> actions) {
    if (subtitle == null && actions.isEmpty) return const SizedBox.shrink();
    final sub = subtitle == null
        ? null
        : Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppType.body,
              color: AppColors.slate,
            ),
          );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: Glass.bar,
        border: Border(bottom: BorderSide(color: Glass.line)),
      ),
      child: actions.isEmpty
          ? sub
          : sub == null
          ? Wrap(spacing: 8, runSpacing: 8, children: actions)
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                sub,
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ),
    );
  }
}
