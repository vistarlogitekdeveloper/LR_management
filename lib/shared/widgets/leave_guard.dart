import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'confirm_dialog.dart';

/// Set by a screen with unsaved work (Create LR) while it is open. Menu taps
/// call [mayLeave] first, so a half-filled form is never dropped silently.
/// The callback returns true when it is fine to leave.
final leaveGuardProvider = StateProvider<Future<bool> Function()?>(
  (ref) => null,
);

/// True when nothing is guarding, or the user agreed to leave.
Future<bool> mayLeave(WidgetRef ref) async {
  final guard = ref.read(leaveGuardProvider);
  return guard == null || await guard();
}

/// "Leave without saving?" — true when the user chooses to leave.
Future<bool> confirmDiscard(BuildContext context, {required String what}) {
  return showConfirmDialog(
    context: context,
    title: 'Leave without saving?',
    message: 'Your changes to this $what will be lost.',
    confirmLabel: 'Leave',
    cancelLabel: 'Keep editing',
  );
}
