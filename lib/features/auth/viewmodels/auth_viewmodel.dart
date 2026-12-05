import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/cloud_sync_repository.dart';

/// Pure business ViewModel managing Google Sign-In, Firebase Auth state,
/// automatic Cloud Firestore sync on login/launch, compulsory taste onboarding
/// verification, and account deletion.
/// Strictly adheres to AGENTS.md Invariants 1 & 3 (Provider only, zero BuildContext).
class AuthViewModel extends ChangeNotifier {
  static const String tasteOnboardingDonePrefix =
      'dilse_taste_onboarding_done_v2_';
  static const String _legacyOnboardingDonePrefix =
      'dilse_taste_onboarding_done_v1_';
  static const String tasteProfilePrefKey = 'dilse_taste_profile_v1';

  final FirebaseAuth? firebaseAuth;
  final GoogleSignIn? googleSignIn;
  final CloudSyncRepository? cloudSyncRepository;

  StreamSubscription<User?>? _authSub;
  User? _user;
  bool _isBusy = false;
  bool _isDisposed = false;
  bool _hasDeferredWelcome = false;
  bool _hasCompletedTasteOnboarding = false;
  bool _isCheckingOnboarding = false;
  String? _errorMessage;

  AuthViewModel({
    this.firebaseAuth,
    this.googleSignIn,
    this.cloudSyncRepository,
  }) {
    if (firebaseAuth != null) {
      _user = firebaseAuth!.currentUser;
      if (_user != null) {
        _isCheckingOnboarding = true;
      }
      _authSub = firebaseAuth!.authStateChanges().listen((user) {
        if (_isDisposed) return;
        _user = user;
        if (user == null) {
          _hasCompletedTasteOnboarding = false;
          _isCheckingOnboarding = false;
          notifyListeners();
        } else {
          _hasCompletedTasteOnboarding = false;
          _isCheckingOnboarding = true;
          notifyListeners();
          unawaited(_checkOnboardingForUser(user.uid));
          unawaited(_syncForUser(user));
        }
      });
      if (_user != null) {
        unawaited(_checkOnboardingForUser(_user!.uid));
        unawaited(_syncForUser(_user!));
      }
    }
  }

  User? get user => _user;
  bool get isSignedIn => _user != null;
  bool get isBusy => _isBusy;
  bool get hasDeferredWelcome => _hasDeferredWelcome;
  bool get shouldShowWelcomeGate =>
      firebaseAuth != null && !isSignedIn && !_hasDeferredWelcome;
  bool get isCheckingTasteOnboarding => isSignedIn && _isCheckingOnboarding;
  bool get shouldShowTasteOnboarding =>
      isSignedIn && !_isCheckingOnboarding && !_hasCompletedTasteOnboarding;
  String? get errorMessage => _errorMessage;

  Future<void> _checkOnboardingForUser(String uid) async {
    bool done = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final localProfile = TasteProfile.tryDecode(
        prefs.getString(tasteProfilePrefKey),
      );
      final v2Done = prefs.getBool('$tasteOnboardingDonePrefix$uid') ?? false;
      final legacyDone =
          prefs.getBool('$_legacyOnboardingDonePrefix$uid') ?? false;

      if (v2Done) {
        done = true;
        if (localProfile != null &&
            localProfile.isComplete &&
            cloudSyncRepository != null) {
          unawaited(
            cloudSyncRepository!
                .saveTasteOnboardingStatus(
                  uid,
                  completed: true,
                  profile: localProfile,
                )
                .catchError((_) {}),
          );
        }
      } else if (legacyDone && (localProfile?.isComplete ?? false)) {
        done = true;
        await prefs.setBool('$tasteOnboardingDonePrefix$uid', true);
        if (cloudSyncRepository != null) {
          unawaited(
            cloudSyncRepository!
                .saveTasteOnboardingStatus(
                  uid,
                  completed: true,
                  profile: localProfile,
                )
                .catchError((_) {}),
          );
        }
      } else if (cloudSyncRepository != null) {
        try {
          final remote = await cloudSyncRepository!
              .fetchTasteOnboardingStatus(uid)
              .timeout(const Duration(seconds: 3));
          if (remote.completed && (remote.tasteProfile?.isComplete ?? false)) {
            done = true;
            await prefs.setString(
              tasteProfilePrefKey,
              remote.tasteProfile!.encode(),
            );
            await prefs.setBool('$tasteOnboardingDonePrefix$uid', true);
          }
        } catch (_) {}
      }
    } catch (_) {
      done = false;
    }

    if (_isDisposed || _user?.uid != uid) return;
    _hasCompletedTasteOnboarding = done;
    _isCheckingOnboarding = false;
    notifyListeners();
  }

  /// Persists verified completion (local + cloud Firestore) for the signed-in
  /// account so complete taste onboarding is enforced once per account.
  Future<void> completeTasteOnboarding({TasteProfile? profile}) async {
    final uid = _user?.uid;
    _hasCompletedTasteOnboarding = true;
    _isCheckingOnboarding = false;
    if (!_isDisposed) {
      notifyListeners();
    }
    if (uid != null && uid.isNotEmpty) {
      TasteProfile? resolvedProfile = profile;
      try {
        final prefs = await SharedPreferences.getInstance();
        if (resolvedProfile != null && resolvedProfile.isComplete) {
          await prefs.setString(tasteProfilePrefKey, resolvedProfile.encode());
        } else {
          resolvedProfile = TasteProfile.tryDecode(
            prefs.getString(tasteProfilePrefKey),
          );
        }
        await prefs.setBool('$tasteOnboardingDonePrefix$uid', true);
      } catch (_) {}

      if (cloudSyncRepository != null) {
        unawaited(
          cloudSyncRepository!
              .saveTasteOnboardingStatus(
                uid,
                completed: true,
                profile: resolvedProfile,
              )
              .catchError((_) {}),
        );
      }
    }
  }

  /// Allows a signed-out listener to dismiss the welcome intro and browse
  /// the main app ("Login Later").
  void deferSignIn() {
    if (_hasDeferredWelcome || _isDisposed) return;
    _hasDeferredWelcome = true;
    notifyListeners();
  }

  String get displayName => (_user?.displayName?.trim().isNotEmpty ?? false)
      ? _user!.displayName!.trim()
      : 'DilSe Listener';

  String get email => _user?.email ?? '';
  String get photoUrl => _user?.photoURL ?? '';

  Future<void> _syncForUser(User user) async {
    if (cloudSyncRepository == null) return;
    try {
      await cloudSyncRepository!.syncUser(
        uid: user.uid,
        email: user.email ?? '',
        displayName: user.displayName ?? '',
        photoUrl: user.photoURL ?? '',
      );
    } catch (e) {
      debugPrint('[CloudSync] Background sync note: $e');
    }
  }

  /// Triggers an immediate non-blocking cloud sync for the signed-in user
  /// (e.g. after playlist creation/modification).
  Future<void> triggerBackgroundSync() async {
    final current = _user ?? firebaseAuth?.currentUser;
    if (current == null || _isDisposed) return;
    await _syncForUser(current);
  }

  Future<bool> signInWithGoogle() async {
    if (firebaseAuth == null || _isBusy) return false;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      UserCredential cred;
      if (kIsWeb) {
        final provider = GoogleAuthProvider()..addScope('email');
        cred = await firebaseAuth!.signInWithPopup(provider);
      } else {
        final gsi = googleSignIn ?? GoogleSignIn(scopes: const ['email']);
        final account = await gsi.signIn();
        if (account == null) {
          _isBusy = false;
          notifyListeners();
          return false;
        }
        final auth = await account.authentication;
        final credential = GoogleAuthProvider.credential(
          accessToken: auth.accessToken,
          idToken: auth.idToken,
        );
        cred = await firebaseAuth!.signInWithCredential(credential);
      }

      _user = cred.user;
      if (_user != null) {
        await _checkOnboardingForUser(_user!.uid);
        await _syncForUser(_user!);
      }
      return _user != null;
    } catch (e) {
      _errorMessage = 'Google Sign-In failed. Please try again.';
      debugPrint('[Auth] Google Sign-In error: $e');
      return false;
    } finally {
      if (!_isDisposed) {
        _isBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> signOut() async {
    if (firebaseAuth == null || _isBusy) return;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (!kIsWeb && googleSignIn != null) {
        await googleSignIn!.signOut().catchError((_) => null);
      }
      await firebaseAuth!.signOut();
      _user = null;
      _hasCompletedTasteOnboarding = false;
      _isCheckingOnboarding = false;
    } catch (e) {
      _errorMessage = 'Sign out failed. Please try again.';
    } finally {
      if (!_isDisposed) {
        _isBusy = false;
        notifyListeners();
      }
    }
  }

  /// Play Store Policy Compliance (AGENTS.md §3.5):
  /// Purges all cloud Firestore data and deletes the Firebase Auth account.
  Future<bool> deleteAccountAndCloudData() async {
    final current = _user ?? firebaseAuth?.currentUser;
    if (current == null || _isBusy) return false;

    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await cloudSyncRepository?.purgeCloudAndSyncMeta(current.uid);
      await current.delete();
      if (!kIsWeb && googleSignIn != null) {
        await googleSignIn!.signOut().catchError((_) => null);
      }
      _user = null;
      _hasCompletedTasteOnboarding = false;
      _isCheckingOnboarding = false;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('$tasteOnboardingDonePrefix${current.uid}');
        await prefs.remove('$_legacyOnboardingDonePrefix${current.uid}');
        await prefs.remove(tasteProfilePrefKey);
      } catch (_) {}
      return true;
    } catch (e) {
      _errorMessage =
          'Please sign out and sign in again before deleting your account.';
      debugPrint('[Auth] Delete account error: $e');
      return false;
    } finally {
      if (!_isDisposed) {
        _isBusy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _authSub?.cancel();
    super.dispose();
  }
}
