import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/ui/login_screen.dart';
import 'package:provider/provider.dart';

class FakeAuthBackend implements AuthBackend {
  @override
  final bool isConfigured;

  AuthUser? _user;
  AuthUser? nextSignInResult;
  Exception? nextSignInError;
  bool signOutCalled = false;

  final _controller = StreamController<AuthUser?>.broadcast();

  FakeAuthBackend({this.isConfigured = true, AuthUser? initialUser})
      : _user = initialUser;

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> get authStateChanges => _controller.stream;

  @override
  Future<AuthUser?> signInWithGoogle() async {
    if (nextSignInError != null) {
      throw nextSignInError!;
    }
    _user = nextSignInResult;
    _controller.add(_user);
    return _user;
  }

  @override
  Future<void> signOut() async {
    signOutCalled = true;
    _user = null;
    _controller.add(null);
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  const sampleUser = AuthUser(
    uid: 'uid-123',
    displayName: 'Deivi Test',
    email: 'deivi@example.com',
    photoUrl: null,
  );

  group('AuthController', () {
    test('initial state cannot access studio', () async {
      final backend = FakeAuthBackend();
      final ctrl = AuthController(backend);

      expect(ctrl.isSignedIn, isFalse);
      expect(ctrl.isGuest, isFalse);
      expect(ctrl.canAccessStudio, isFalse);
      expect(ctrl.isLoading, isFalse);
      expect(ctrl.errorMessage, isNull);

      ctrl.dispose();
      await backend.dispose();
    });

    test('continueAsGuest enables canAccessStudio', () async {
      final backend = FakeAuthBackend();
      final ctrl = AuthController(backend);

      ctrl.continueAsGuest();
      expect(ctrl.isGuest, isTrue);
      expect(ctrl.isSignedIn, isFalse);
      expect(ctrl.canAccessStudio, isTrue);

      ctrl.dispose();
      await backend.dispose();
    });

    test('signInWithGoogle success sets user and clears guest mode', () async {
      final backend = FakeAuthBackend()..nextSignInResult = sampleUser;
      final ctrl = AuthController(backend);
      ctrl.continueAsGuest();

      final ok = await ctrl.signInWithGoogle();
      expect(ok, isTrue);
      expect(ctrl.user, sampleUser);
      expect(ctrl.isSignedIn, isTrue);
      expect(ctrl.isGuest, isFalse);
      expect(ctrl.canAccessStudio, isTrue);
      expect(ctrl.isLoading, isFalse);
      expect(ctrl.errorMessage, isNull);

      ctrl.dispose();
      await backend.dispose();
    });

    test('signInWithGoogle cancelled leaves no error', () async {
      final backend = FakeAuthBackend()..nextSignInResult = null;
      final ctrl = AuthController(backend);

      final ok = await ctrl.signInWithGoogle();
      expect(ok, isFalse);
      expect(ctrl.user, isNull);
      expect(ctrl.errorMessage, isNull);
      expect(ctrl.isLoading, isFalse);

      ctrl.dispose();
      await backend.dispose();
    });

    test('signInWithGoogle failure sets Spanish errorMessage and resets loading',
        () async {
      final backend = FakeAuthBackend()
        ..nextSignInError = const AuthException('Error de prueba en español.');
      final ctrl = AuthController(backend);

      final ok = await ctrl.signInWithGoogle();
      expect(ok, isFalse);
      expect(ctrl.errorMessage, 'Error de prueba en español.');
      expect(ctrl.isLoading, isFalse);

      ctrl.dispose();
      await backend.dispose();
    });

    test('signOut clears user and guest mode', () async {
      final backend = FakeAuthBackend(initialUser: sampleUser);
      final ctrl = AuthController(backend);
      expect(ctrl.canAccessStudio, isTrue);

      await ctrl.signOut();
      expect(backend.signOutCalled, isTrue);
      expect(ctrl.user, isNull);
      expect(ctrl.isGuest, isFalse);
      expect(ctrl.canAccessStudio, isFalse);

      ctrl.dispose();
      await backend.dispose();
    });
  });

  testWidgets('LoginScreen renders actions and enters guest mode',
      (tester) async {
    final backend = FakeAuthBackend(isConfigured: false);
    final ctrl = AuthController(backend);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: ctrl,
        child: const MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Canlab'), findsOneWidget);
    expect(find.text('Continuar con Google'), findsOneWidget);
    expect(find.text('Continuar sin cuenta'), findsOneWidget);

    await tester.tap(find.text('Continuar sin cuenta'));
    await tester.pump();
    expect(ctrl.isGuest, isTrue);

    ctrl.dispose();
    await backend.dispose();
  });
}
