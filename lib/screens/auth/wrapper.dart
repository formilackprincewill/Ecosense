import 'package:ecosense/providers/auth_provider.dart';
import 'package:ecosense/screens/auth/login.dart';
import 'package:ecosense/screens/nav_wrapper.dart';
import 'package:ecosense/screens/onboarding.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool? _hasSeenOnboarding;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
  }

  Future<void> _checkOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(OnboardingScreen.seenKey) ?? false;
      if (mounted) {
        setState(() => _hasSeenOnboarding = seen);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _hasSeenOnboarding = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();

    if (_hasSeenOnboarding == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return StreamBuilder<AuthState>(
      stream: authProvider.authStateChanges,
      builder: (context, snapshot) {
        final session =
            snapshot.data?.session ?? Supabase.instance.client.auth.currentSession;

        if (session != null) {
          return const NavWrapper();
        }

        if (_hasSeenOnboarding == false) {
          return OnboardingScreen(
            onCompleted: () => setState(() => _hasSeenOnboarding = true),
          );
        }

        return const SignInPage();
      },
    );
  }
}
