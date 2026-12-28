import 'dart:async';

import 'package:flutter/foundation.dart';

import '../auth/auth_service.dart';

class AuthController extends ChangeNotifier {
  final AuthBackend _backend;
  StreamSubscription<AuthUser?>? _authSub;

  AuthUser? _user;
  bool _isGuest = false;
  bool _isLoading = false;
  String? _errorMessage;

  AuthController(this._backend) {
    _user = _backend.currentUser;
    _authSub = _backend.authStateChanges.listen((user) {
      _user = user;
      if (user != null) {
        _isGuest = false;
      }
      notifyListeners();
    });
  }

  AuthUser? get user => _user;
  bool get isGuest => _isGuest;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isFirebaseConfigured => _backend.isConfigured;
  bool get isSignedIn => _user != null;
  bool get canAccessStudio => _user != null || _isGuest;

  Future<bool> signInWithGoogle() async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final signedIn = await _backend.signInWithGoogle();
      if (signedIn == null) {
        return false;
      }
      _user = signedIn;
      _isGuest = false;
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (e) {
      _errorMessage = 'No se pudo iniciar sesión con Google: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void continueAsGuest() {
    _isGuest = true;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> signOut() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _backend.signOut();
    } finally {
      _user = null;
      _isGuest = false;
      _errorMessage = null;
      _isLoading = false;
      notifyListeners();
    }
  }

  void returnToLogin() {
    _isGuest = false;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}
