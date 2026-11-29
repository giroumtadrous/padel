import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';

/// Shown on screens that need an account when nobody is signed in, instead
/// of letting the screen load and fail with a permission error.
class SignInPrompt extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const SignInPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(32, 24, 32, MediaQuery.paddingOf(context).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 42, color: AppColors.primary),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.push('/login'),
              style: ElevatedButton.styleFrom(minimumSize: const Size(220, 50)),
              child: const Text('Sign in'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.go('/venues'),
              child: const Text('Browse courts'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [child] to signed-in users and a [SignInPrompt] to guests.
/// [onSignedIn] runs when someone signs in while the screen is open, so the
/// screen can (re)load its data.
class RequiresSignIn extends StatelessWidget {
  final Widget child;
  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onSignedIn;

  const RequiresSignIn({
    super.key,
    required this.child,
    required this.icon,
    required this.title,
    required this.message,
    this.onSignedIn,
  });

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listenWhen: (prev, curr) => prev is! AuthAuthenticated && curr is AuthAuthenticated,
      listener: (_, __) => onSignedIn?.call(),
      buildWhen: (prev, curr) => (prev is AuthAuthenticated) != (curr is AuthAuthenticated),
      builder: (context, auth) => auth is AuthAuthenticated
          ? child
          : SignInPrompt(icon: icon, title: title, message: message),
    );
  }
}
