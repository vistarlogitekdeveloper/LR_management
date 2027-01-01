import '../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'app_button.dart';
import '../../core/theme/app_type.dart';
import '../../core/theme/glass.dart';

Future<bool> showConfirmDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  bool destructive = true,
}) async {
  final result = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialog(
      icon: destructive ? Icons.warning_amber_outlined : Icons.help_outline,
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          message,
          style: const TextStyle(color: AppColors.ink, fontSize: AppType.body),
        ),
      ),
      actions: [
        AppButton(
          label: cancelLabel,
          kind: BtnKind.ghost,
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
        AppButton(
          label: confirmLabel,
          kind: destructive ? BtnKind.danger : BtnKind.primary,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    ),
  );
  return result == true;
}
