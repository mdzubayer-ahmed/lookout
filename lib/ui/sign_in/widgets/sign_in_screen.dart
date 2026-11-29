import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../view_models/sign_in_view_model.dart';

/// Screen 1 Sign in `/sign-in` (wireframe 1). On success the auth gate
/// opens Watches.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  static const emailKey = ValueKey('sign-in-email');
  static const passwordKey = ValueKey('sign-in-password');

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(signInViewModelProvider);
    final vm = ref.read(signInViewModelProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final enabled = !state.busy;

    Widget buttonChild(SignInAction action, String label) =>
        state.pending == action
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label);

    final message = state.error ?? state.notice;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(LookoutSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Lookout',
                      style: text.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: LookoutSpacing.xs),
                    Text(
                      'Watches the web for you',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: LookoutSpacing.xl),
                    TextField(
                      key: SignInScreen.emailKey,
                      controller: _email,
                      enabled: enabled,
                      onChanged: vm.setEmail,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                        labelText: 'Email',
                        errorText: state.emailError,
                      ),
                    ),
                    const SizedBox(height: LookoutSpacing.md),
                    TextField(
                      key: SignInScreen.passwordKey,
                      controller: _password,
                      enabled: enabled,
                      onChanged: vm.setPassword,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => vm.signIn(),
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        errorText: state.passwordError,
                      ),
                    ),
                    const SizedBox(height: LookoutSpacing.lg),
                    if (message != null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: text.bodyMedium?.copyWith(
                            color: state.error != null
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: LookoutSpacing.sm),
                    ],
                    FilledButton(
                      onPressed: enabled ? vm.signIn : null,
                      child: buttonChild(SignInAction.signIn, 'Sign in'),
                    ),
                    const SizedBox(height: LookoutSpacing.sm),
                    TextButton(
                      onPressed: enabled ? vm.createAccount : null,
                      child: buttonChild(
                        SignInAction.createAccount,
                        'Create an account',
                      ),
                    ),
                    TextButton(
                      onPressed: enabled ? vm.resetPassword : null,
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                      child: buttonChild(
                        SignInAction.resetPassword,
                        'Forgot password?',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
