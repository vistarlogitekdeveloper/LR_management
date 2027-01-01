import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_type.dart';

/// A failure message: the same floating bar as every other message (see the
/// app theme), with a red marker so it is not read as a success, and kept
/// on screen longer so there is time to read it.
SnackBar errorSnackBar(String message) => SnackBar(
  duration: const Duration(seconds: 6),
  showCloseIcon: true,
  content: Row(
    children: [
      const Icon(Icons.error_outline, color: Color(0xFFFF8A80), size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(message)),
    ],
  ),
);

/// The look shared by every message bar.
const appSnackBarTheme = SnackBarThemeData(
  behavior: SnackBarBehavior.floating,
  backgroundColor: AppColors.ink,
  contentTextStyle: TextStyle(color: AppColors.white, fontSize: AppType.body),
  actionTextColor: Color(0xFFF3C6EA),
  closeIconColor: Color(0xFFCFC6D3),
  elevation: 4,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  ),
);
