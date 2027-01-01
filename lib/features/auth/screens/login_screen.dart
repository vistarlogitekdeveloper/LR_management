import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/brand_logo.dart';
import '../../../shared/widgets/labeled_field.dart';
import '../data/login_prefs.dart';
import '../providers/auth_provider.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';
import '../../../core/theme/app_spacing.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  bool _rememberMe = false;
  bool _prefsLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadRemembered();
  }

  /// Prefill the username from the last "Remember me" sign-in, if any.
  Future<void> _loadRemembered() async {
    final saved = await LoginPrefs.load();
    if (!mounted) return;
    setState(() {
      _rememberMe = saved.remember;
      if (saved.username.isNotEmpty) _userCtrl.text = saved.username;
      _prefsLoaded = true;
    });
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // Client-side validation first — don't hit the network for an empty form.
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final username = _userCtrl.text.trim();
    final ok = await ref
        .read(authProvider.notifier)
        .login(username, _passCtrl.text);
    if (!mounted) return;
    if (ok) {
      // Close the autofill context on success so the browser / password manager
      // is prompted to save or update the saved credentials. Only on success —
      // a failed attempt shouldn't offer to save a wrong password.
      TextInput.finishAutofillContext();
      // Persist (or clear) the remembered username only after a successful
      // sign-in, so a failed attempt never changes what's stored.
      await LoginPrefs.save(remember: _rememberMe, username: username);
      if (!mounted) return;
      context.go('/dashboard');
    }
    // On failure keep BOTH fields as-is — the user usually needs to tweak
    // one character, not retype the whole thing. The "Invalid credentials"
    // banner already tells them what went wrong.
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final form = _Form(
      formKey: _formKey,
      userCtrl: _userCtrl,
      passCtrl: _passCtrl,
      loading: auth.loading,
      error: auth.error,
      rememberMe: _rememberMe,
      autofocusUsername: _prefsLoaded && _userCtrl.text.isEmpty,
      onRememberChanged: (v) => setState(() => _rememberMe = v),
      onSubmit: _submit,
      compact: !isWide,
    );

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: GlassShadow(
                    shadows: Glass.sheetShadow,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      child: Container(
                        decoration: Glass.pane(),
                        child: isWide
                            ? IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Expanded(child: _Hero()),
                                    Expanded(child: form),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [const _Hero(compact: true), form],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The logo on a light pane: its magenta letters vanish on the plum panel.
class _LogoChip extends StatelessWidget {
  final double height;
  const _LogoChip({required this.height});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: Glass.sheet,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: BrandLogo(height: height),
  );
}

class _Hero extends StatelessWidget {
  final bool compact;
  const _Hero({this.compact = false});

  @override
  Widget build(BuildContext context) {
    // Mobile: a slim branded header (logo + one-line title) so the login form
    // sits near the top and needs little scrolling.
    if (compact) {
      return Container(
        decoration: const BoxDecoration(gradient: AppColors.loginHeroGradient),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: const Row(
          children: [
            _LogoChip(height: 32),
            SizedBox(width: 16),
            Expanded(
              child: Text(
                'Vistar Transport Management System (VTMS)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: AppType.title,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.loginHeroGradient),
      padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _LogoChip(height: 48),
          const SizedBox(height: 32),
          const Text(
            'Vistar Transport\nManagement System (VTMS)',
            style: TextStyle(
              color: Colors.white,
              fontSize: AppType.display,
              fontWeight: FontWeight.w800,
              height: 1.1,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Generate LRs, track consignments, manage masters and freight billing — all in one place.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: AppType.body,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 40),
          _TrustPoints(),
        ],
      ),
    );
  }
}

/// A short list of reassurance bullets on the hero panel — replaces the old
/// demo-credentials card, which must not ship to a client.
class _TrustPoints extends StatelessWidget {
  static const _points = [
    (Icons.verified_user_outlined, 'Role-based access & audit trail'),
    (Icons.lock_outline, 'Encrypted sessions'),
    (Icons.support_agent_outlined, 'Vistar Logitek support'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (icon, text) in _points)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: Colors.white.withValues(alpha: 0.9),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  text,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Form extends StatefulWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController userCtrl;
  final TextEditingController passCtrl;
  final bool loading;
  final String? error;
  final bool compact;
  final bool rememberMe;
  final bool autofocusUsername;
  final ValueChanged<bool> onRememberChanged;
  final VoidCallback onSubmit;

  const _Form({
    required this.formKey,
    required this.userCtrl,
    required this.passCtrl,
    required this.loading,
    required this.error,
    required this.rememberMe,
    required this.autofocusUsername,
    required this.onRememberChanged,
    required this.onSubmit,
    this.compact = false,
  });

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  bool _obscurePassword = true; // hidden by default; the eye icon toggles it

  String? _validateUsername(String? v) {
    if ((v ?? '').trim().isEmpty) return 'Username is required';
    return null;
  }

  String? _validatePassword(String? v) {
    if ((v ?? '').isEmpty) return 'Password is required';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 24 : 48,
        vertical: compact ? 24 : 56,
      ),
      child: Form(
        key: widget.formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text(
              'Welcome back',
              style: TextStyle(
                fontSize: AppType.display,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sign in to continue dispatching',
              style: TextStyle(color: AppColors.slate, fontSize: AppType.body),
            ),
            SizedBox(height: compact ? 24 : 32),
            // AutofillGroup links the username + password fields into ONE
            // autofill context. Without it each field is its own scope, so the
            // browser/password-manager fills only the field you clicked (the
            // username) and leaves the password blank.
            AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LabeledField(
                    label: 'Username',
                    required: true,
                    child: TextFormField(
                      controller: widget.userCtrl,
                      autofocus: widget.autofocusUsername,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      // Use readOnly instead of enabled:false — on Flutter Web,
                      // disabling a TextField forces a DOM rebuild that wipes the
                      // displayed value, making it look like the field cleared.
                      readOnly: widget.loading,
                      validator: _validateUsername,
                      decoration: const InputDecoration(
                        hintText: 'Enter your username',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  LabeledField(
                    label: 'Password',
                    required: true,
                    child: TextFormField(
                      controller: widget.passCtrl,
                      obscureText: _obscurePassword,
                      // readOnly keeps the value visible during the API call;
                      // enabled:false would visually wipe it on Flutter Web.
                      readOnly: widget.loading,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      validator: _validatePassword,
                      onFieldSubmitted: (_) =>
                          widget.loading ? null : widget.onSubmit(),
                      decoration: InputDecoration(
                        hintText: 'Enter your password',
                        // Eye icon to show / hide the password.
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: AppColors.slate,
                            size: 20,
                          ),
                          onPressed: widget.loading
                              ? null
                              : () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.error != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: AppColors.danger,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.error!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                          fontSize: AppType.body,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            _RememberRow(
              rememberMe: widget.rememberMe,
              onChanged: widget.loading ? null : widget.onRememberChanged,
            ),
            const SizedBox(height: 16),
            AppButton(
              label: widget.loading ? 'Signing in…' : 'Sign in',
              icon: Icons.login_outlined,
              expanded: true,
              loading: widget.loading,
              onPressed: widget.onSubmit,
            ),
            SizedBox(height: compact ? 16 : 24),
            const Center(
              child: Text(
                '© Vistar Logitek Pvt Ltd',
                style: TextStyle(
                  color: AppColors.slate,
                  fontSize: AppType.small,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Remember me" checkbox on the left, "Forgot password?" on the right.
class _RememberRow extends StatelessWidget {
  final bool rememberMe;
  final ValueChanged<bool>? onChanged;

  const _RememberRow({required this.rememberMe, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? () => onChanged!(!rememberMe) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Checkbox(
                    value: rememberMe,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    activeColor: AppColors.plum,
                    onChanged: enabled ? (v) => onChanged!(v ?? false) : null,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Remember me',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Spacer(),
        TextButton(
          onPressed: enabled ? () => context.go('/forgot-password') : null,
          child: const Text('Forgot password?'),
        ),
      ],
    );
  }
}
