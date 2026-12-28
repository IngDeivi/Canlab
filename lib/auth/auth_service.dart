import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:google_sign_in/google_sign_in.dart';

class AuthUser {
  final String uid;
  final String? displayName;
  final String? email;
  final String? photoUrl;

  const AuthUser({
    required this.uid,
    this.displayName,
    this.email,
    this.photoUrl,
  });

  String get displayLabel {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final mail = email?.trim();
    if (mail != null && mail.isNotEmpty) return mail;
    return 'Usuario de Google';
  }

  String get initial {
    final label = displayLabel.trim();
    return label.isNotEmpty ? label[0].toUpperCase() : 'U';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthUser &&
          uid == other.uid &&
          displayName == other.displayName &&
          email == other.email &&
          photoUrl == other.photoUrl;

  @override
  int get hashCode => Object.hash(uid, displayName, email, photoUrl);
}

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

abstract class AuthBackend {
  bool get isConfigured;
  AuthUser? get currentUser;
  Stream<AuthUser?> get authStateChanges;

  /// Returns the signed-in [AuthUser], or `null` if the user cancelled.
  /// Throws [AuthException] on failure.
  Future<AuthUser?> signInWithGoogle();

  Future<void> signOut();
}

class FirebaseAuthBackend implements AuthBackend {
  @override
  final bool isConfigured;

  bool _googleInitialized = false;

  FirebaseAuthBackend({required this.isConfigured});

  AuthUser? _mapUser(fb.User? user) {
    if (user == null) return null;
    return AuthUser(
      uid: user.uid,
      displayName: user.displayName,
      email: user.email,
      photoUrl: user.photoURL,
    );
  }

  @override
  AuthUser? get currentUser {
    if (!isConfigured) return null;
    return _mapUser(fb.FirebaseAuth.instance.currentUser);
  }

  @override
  Stream<AuthUser?> get authStateChanges {
    if (!isConfigured) return const Stream.empty();
    return fb.FirebaseAuth.instance.authStateChanges().map(_mapUser);
  }

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    await GoogleSignIn.instance.initialize();
    _googleInitialized = true;
  }

  @override
  Future<AuthUser?> signInWithGoogle() async {
    if (!isConfigured) {
      throw const AuthException(
        'Firebase aún no está configurado. Agrega android/app/google-services.json y vuelve a compilar la app.',
      );
    }

    try {
      await _ensureGoogleInitialized();
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(
          'No se recibió el token de autenticación de Google. Verifica el SHA-1 y google-services.json en Firebase.',
        );
      }

      final credential = fb.GoogleAuthProvider.credential(idToken: idToken);
      final result =
          await fb.FirebaseAuth.instance.signInWithCredential(credential);
      final mapped = _mapUser(result.user);
      if (mapped == null) {
        throw const AuthException(
          'No se pudo obtener el perfil del usuario tras iniciar sesión.',
        );
      }
      return mapped;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw AuthException(_mapGoogleError(e));
    } on fb.FirebaseAuthException catch (e) {
      throw AuthException(_mapFirebaseError(e));
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException('No se pudo iniciar sesión con Google: $e');
    }
  }

  @override
  Future<void> signOut() async {
    if (!isConfigured) return;
    try {
      await _ensureGoogleInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Ignore non-fatal Google Sign-In sign-out errors so Firebase sign-out still completes.
    }
    await fb.FirebaseAuth.instance.signOut();
  }

  String _mapGoogleError(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.clientConfigurationError:
        return 'Error de configuración de Google Sign-In. Verifica google-services.json y el SHA-1 en Firebase.';
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'Google Play Services no está configurado correctamente en este dispositivo.';
      case GoogleSignInExceptionCode.uiUnavailable:
        return 'No se pudo abrir la ventana de inicio de sesión de Google.';
      case GoogleSignInExceptionCode.userMismatch:
        return 'La cuenta de Google seleccionada no coincide.';
      default:
        final desc = e.description?.trim();
        if (desc != null && desc.isNotEmpty) {
          return 'Error de Google Sign-In: $desc';
        }
        return 'Error al iniciar sesión con Google (${e.code.name}).';
    }
  }

  String _mapFirebaseError(fb.FirebaseAuthException e) {
    switch (e.code) {
      case 'network-request-failed':
        return 'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.';
      case 'user-disabled':
        return 'Esta cuenta ha sido deshabilitada.';
      case 'account-exists-with-different-credential':
        return 'Ya existe una cuenta con este correo usando otro método de acceso.';
      case 'invalid-credential':
        return 'Las credenciales de Google no son válidas o expiraron.';
      case 'operation-not-allowed':
        return 'El acceso con Google no está habilitado en Firebase Authentication.';
      default:
        return e.message ?? 'Error de autenticación (${e.code}).';
    }
  }
}
