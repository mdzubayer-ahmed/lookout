import 'package:flutter/material.dart';

import '../../core/widgets/placeholder_screen.dart';

/// Sign in `/sign-in`. Placeholder until its slice (see PLAN.md).
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(title: 'Sign in', route: '/sign-in');
  }
}
