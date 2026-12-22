import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

class AppTopbar extends StatelessWidget implements PreferredSizeWidget {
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
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    // One slim line on desktop (title, then the subtitle in grey, then the
    // actions) so the page content starts high. Phones stack a one-line
    // subtitle under a smaller title.
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < 600;
    // Title + actions can't share one line on narrower viewports (e.g. with
    // devtools open) — stack the actions below the title to avoid overflow.
    final stackActions = actions.isNotEmpty && width < 900;
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: mobile ? 17 : 20,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
        letterSpacing: -0.4,
      ),
    );
    final subtitleText = subtitle == null
        ? null
        : Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: AppColors.slate),
          );
    final Widget titleBlock = mobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleText,
              if (subtitleText != null) ...[
                const SizedBox(height: 2),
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
                    text: '   ${subtitle!}',
                    style: const TextStyle(
                      fontSize: 13,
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
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.symmetric(
        horizontal: mobile ? 12 : 16,
        vertical: mobile ? 8 : 10,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      alignment: Alignment.centerLeft,
      // On narrow viewports, actions can't share a single line with the title
      // without overflowing — stack the title and wrap the actions below.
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
}
