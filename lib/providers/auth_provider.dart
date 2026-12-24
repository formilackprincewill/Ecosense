// lib/providers/auth_provider.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ecosense/models/data_point.dart';
import 'package:ecosense/models/user.dart';
import 'package:ecosense/services/data_service.dart';

class AuthProvider with ChangeNotifier {
  final SupabaseClient _supabase = Supabase.instance.client;
  final DataService _dataService = DataService();
  StreamSubscription<AuthState>? _authSub;

  User? get user => _supabase.auth.currentUser;
  UserProfile? _userProfile;
  UserStats? _userStats;
  List<DataPoint> _contributionHistory = [];
  bool _isLoadingProfile = false;

  UserProfile? get userProfile => _userProfile;
  UserStats? get userStats => _userStats;
  List<DataPoint> get contributionHistory => _contributionHistory;
  bool get isLoadingProfile => _isLoadingProfile;
  bool get isLoggedIn => user != null;

  int get totalContributions =>
      _userStats?.contributionCount ?? _contributionHistory.length;

  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  AuthProvider() {
    // Hydrate immediately if a session already exists on app startup
    final existingUser = _supabase.auth.currentUser;
    if (existingUser != null) {
      _hydrateUser(existingUser.id);
    }

    _authSub = _supabase.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      if (session != null) {
        await _hydrateUser(session.user.id);
      } else {
        _userProfile = null;
        _userStats = null;
        _contributionHistory = [];
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _hydrateUser(String userId) async {
    _isLoadingProfile = true;
    notifyListeners();
    await Future.wait([
      _fetchUserProfile(userId),
      _fetchContributionHistory(userId),
      _fetchUserStats(userId),
    ]);
    _isLoadingProfile = false;
    notifyListeners();
  }

  Future<void> _fetchUserProfile(String userId) async {
    try {
      final response = await _supabase
          .from('users')
          .select()
          .eq('id', userId)
          .maybeSingle();

      if (response != null) {
        _userProfile = UserProfile.fromJson(response);
      } else {
        final currentUser = user;
        if (currentUser != null) {
          final fallbackName =
              (currentUser.userMetadata?['display_name'] ??
                      currentUser.userMetadata?['full_name'] ??
                      currentUser.email?.split('@').first ??
                      'Anonymous')
                  .toString();
          final newProfileMap = {
            'id': currentUser.id,
            'email': currentUser.email ?? 'No Email',
            'display_name': fallbackName,
            'points': 0,
          };
          try {
            await _supabase.from('users').upsert(newProfileMap);
          } catch (_) {
            // If DB trigger already created or RLS prevents client insert, re-fetch below
          }
          _userProfile = UserProfile.fromJson(newProfileMap);
        } else {
          _userProfile = null;
        }
      }
    } catch (_) {
      // Preserve last known profile on transient network errors
    }
  }

  Future<void> _fetchContributionHistory(String userId) async {
    try {
      _contributionHistory = await _dataService.fetchUserDataPoints(
        userId,
        limit: 50,
      );
    } catch (_) {
      _contributionHistory = [];
    }
  }

  Future<void> _fetchUserStats(String userId) async {
    try {
      _userStats = await _dataService.fetchUserStats(userId);
    } catch (_) {}
  }

  Future<void> refreshUserProfile() async {
    final currentUser = user;
    if (currentUser != null) {
      await _fetchUserProfile(currentUser.id);
      notifyListeners();
    }
  }

  Future<void> refreshUserProfileAndHistory() async {
    final currentUser = user;
    if (currentUser != null) {
      await _hydrateUser(currentUser.id);
    }
  }

  Future<Map<String, dynamic>> registerWithEmailAndPassword({
    required String email,
    required String password,
    required String name,
  }) async {
    try {
      final AuthResponse res = await _supabase.auth.signUp(
        email: email,
        password: password,
        data: {'display_name': name},
      );
      final signedUpUser = res.user;
      if (signedUpUser != null) {
        // Supabase returns empty identities when an email is already registered
        if (signedUpUser.identities != null && signedUpUser.identities!.isEmpty) {
          return {
            'success': false,
            'error':
                'An account with this email already exists. Please sign in or use Forgot Password.',
          };
        }

        // Attempt profile upsert only if we have an active session; otherwise
        // the `on_auth_user_created` DB trigger handles profile creation.
        if (res.session != null) {
          try {
            await _supabase.from('users').upsert({
              'id': signedUpUser.id,
              'email': email,
              'display_name': name,
              'points': 0,
            });
          } catch (_) {}
        }

        return {
          'success': true,
          'user': signedUpUser,
          'requiresConfirmation': res.session == null,
        };
      }
      return {
        'success': false,
        'error': 'Registration succeeded but user object is null.',
      };
    } on AuthException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (e) {
      return {'success': false, 'error': 'An unexpected error occurred: $e'};
    }
  }

  Future<Map<String, dynamic>> loginWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final AuthResponse res = await _supabase.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (res.user != null) return {'success': true, 'user': res.user};
      return {
        'success': false,
        'error': 'Login succeeded but user object is null.',
      };
    } on AuthException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (_) {
      return {
        'success': false,
        'error': 'An unexpected error occurred during login.',
      };
    }
  }

  Future<Map<String, dynamic>> sendPasswordResetEmail(String email) async {
    try {
      await _supabase.auth.resetPasswordForEmail(email);
      return {
        'success': true,
        'message': 'Password reset email sent! Check your inbox.',
      };
    } on AuthException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (_) {
      return {'success': false, 'error': 'An unexpected error occurred.'};
    }
  }

  Future<void> signOut() async {
    await _supabase.auth.signOut();
  }

  Future<Map<String, dynamic>> signInWithGoogle() async {
    try {
      final success = await _supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb
            ? Uri.base.origin
            : 'io.supabase.ecosense://login-callback/',
      );
      if (success) {
        return {'success': true};
      }
      return {'success': false, 'error': 'Google Sign-In was cancelled.'};
    } on AuthException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (e) {
      return {'success': false, 'error': 'Google Sign-In failed: $e'};
    }
  }

  Future<Map<String, dynamic>> updateUserProfile({
    String? name,
  }) async {
    final currentUser = user;
    if (currentUser == null) {
      return {'success': false, 'error': 'No user logged in.'};
    }
    try {
      final trimmedName = name?.trim();
      if (trimmedName != null && trimmedName.isNotEmpty) {
        await _supabase
            .from('users')
            .update({'display_name': trimmedName})
            .eq('id', currentUser.id);

        // Keep auth metadata in sync too
        try {
          await _supabase.auth.updateUser(
            UserAttributes(data: {'display_name': trimmedName}),
          );
        } catch (_) {}

        if (_userProfile != null) {
          _userProfile = _userProfile!.copyWith(name: trimmedName);
          notifyListeners();
        } else {
          await refreshUserProfile();
        }
      }
      return {'success': true, 'message': 'Profile updated successfully!'};
    } on PostgrestException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (e) {
      return {'success': false, 'error': 'Failed to update profile: $e'};
    }
  }

  /// Verifies the user's current password via re-authentication before updating.
  Future<Map<String, dynamic>> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    final currentUser = user;
    final email = currentUser?.email;
    if (currentUser == null || email == null || email.isEmpty) {
      return {
        'success': false,
        'error': 'No authenticated email account found.',
      };
    }

    try {
      // 1. Re-authenticate with old password to verify identity
      await _supabase.auth.signInWithPassword(
        email: email,
        password: oldPassword,
      );
    } on AuthException {
      return {
        'success': false,
        'error': 'Current password is incorrect. Please try again.',
      };
    }

    try {
      // 2. Apply new password
      await _supabase.auth.updateUser(UserAttributes(password: newPassword));
      return {'success': true, 'message': 'Password changed successfully!'};
    } on AuthException catch (e) {
      return {'success': false, 'error': e.message};
    } catch (e) {
      return {'success': false, 'error': 'Failed to change password: $e'};
    }
  }
}
