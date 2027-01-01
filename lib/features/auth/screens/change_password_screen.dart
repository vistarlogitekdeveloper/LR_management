import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/auth_rules.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_type.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../../../shared/widgets/section_title.dart';
import '../../masters/widgets/master_actions.dart';
import '../../shell/widgets/app_topbar.dart';
import '../providers/auth_provider.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/breakpoints.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key, this.first = false});

  /// Right after signing in with a password that someone else set: this page is
  /// all there is until they have chosen their own, or signed out.
  final bool first;

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _saving = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(authProvider.notifier)
          .changePassword(
            currentPassword: _currentCtrl.text,
            newPassword: _newCtrl.text,
          );
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Password updated. Please sign in with your new password.',
          ),
          backgroundColor: AppColors.ok,
        ),
      );
      // Changing the password revokes every refresh token server-side, so this
      // session is dead. Sign out (clears stored tokens) — the router then
      // redirects to /login.
      await ref.read(authProvider.notifier).logout();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(errorSnackBar(_errorMessage(e)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The backend returns a deliberately-generic "Password change failed." for a
  /// wrong current password (code OLD_PASSWORD_MISMATCH) — translate it into a
  /// clear, specific message. Everything else uses the server's own message.
  String _errorMessage(Object e) {
    final err = e is DioException ? e.error : e;
    if (err is ApiException && err.code == 'OLD_PASSWORD_MISMATCH') {
      return widget.first
          ? 'The temporary password is incorrect'
          : 'Current password is incorrect';
    }
    return MasterActions.messageFor(e);
  }

  Widget _passwordField({
    required String label,
    required TextEditingController controller,
    required bool obscure,
    required VoidCallback onToggle,
    required String? Function(String?) validator,
    TextInputAction textInputAction = TextInputAction.next,
    void Function(String)? onSubmitted,
  }) {
    return LabeledField(
      label: label,
      required: true,
      child: TextFormField(
        controller: controller,
        obscureText: obscure,
        enabled: !_saving,
        textInputAction: textInputAction,
        onFieldSubmitted: onSubmitted,
        validator: validator,
        decoration: InputDecoration(
          suffixIcon: IconButton(
            tooltip: obscure ? 'Show password' : 'Hide password',
            icon: Icon(
              obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              color: AppColors.slate,
              size: 20,
            ),
            onPressed: onToggle,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final gap = isMobile ? 8.0 : 16.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: widget.first
                ? 'Choose your own password'
                : 'Change Password',
            subtitle: 'Min 6 chars, 1 number',
            actions: [
              if (widget.first)
                AppButton(
                  label: 'Sign out',
                  kind: BtnKind.ghost,
                  icon: Icons.logout_outlined,
                  onPressed: () => ref.read(authProvider.notifier).logout(),
                )
              else
                AppButton(
                  label: 'Back',
                  kind: BtnKind.ghost,
                  icon: Icons.arrow_back_outlined,
                  onPressed: () => context.go('/profile'),
                ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: AppSpacing.pageInsets(context),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: AppCard(
                    padding: EdgeInsets.all(isMobile ? 16 : 24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SectionTitle(
                            icon: Icons.lock_outline,
                            title: 'Set new password',
                          ),
                          if (widget.first) ...[
                            const Text(
                              'You signed in with a temporary password, which '
                              'someone else has seen. Choose one that only you '
                              'know, and sign in with it.\n\n'
                              'If you no longer have the temporary one, sign '
                              'out and use "Forgot password?", or ask your '
                              'administrator.',
                              style: TextStyle(
                                color: AppColors.slate,
                                fontSize: AppType.body,
                                height: 1.4,
                              ),
                            ),
                            SizedBox(height: gap),
                          ],
                          _passwordField(
                            label: widget.first
                                ? 'Temporary password'
                                : 'Current password',
                            controller: _currentCtrl,
                            obscure: _obscureCurrent,
                            onToggle: () => setState(
                              () => _obscureCurrent = !_obscureCurrent,
                            ),
                            validator: (v) =>
                                (v?.isEmpty ?? true) ? 'Required' : null,
                          ),
                          SizedBox(height: gap),
                          _passwordField(
                            label: 'New password',
                            controller: _newCtrl,
                            obscure: _obscureNew,
                            onToggle: () =>
                                setState(() => _obscureNew = !_obscureNew),
                            validator: (v) {
                              if (v == null || v.length < kMinPasswordLength) {
                                return 'Min $kMinPasswordLength characters';
                              }
                              if (v.length > 128) {
                                return 'Max 128 characters';
                              }
                              if (!RegExp(r'\d').hasMatch(v)) {
                                return 'Must contain a number';
                              }
                              if (v == _currentCtrl.text) {
                                return 'New password must be different';
                              }
                              return null;
                            },
                          ),
                          SizedBox(height: gap),
                          _passwordField(
                            label: 'Confirm new password',
                            controller: _confirmCtrl,
                            obscure: _obscureConfirm,
                            onToggle: () => setState(
                              () => _obscureConfirm = !_obscureConfirm,
                            ),
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                            validator: (v) {
                              if (v?.isEmpty ?? true) return 'Required';
                              if (v != _newCtrl.text) {
                                return 'Passwords do not match';
                              }
                              return null;
                            },
                          ),
                          SizedBox(height: isMobile ? 16 : 24),
                          AppButton(
                            label: _saving ? 'Updating…' : 'Update password',
                            icon: Icons.save_outlined,
                            expanded: true,
                            loading: _saving,
                            onPressed: _submit,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
