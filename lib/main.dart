import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth/auth_service.dart';
import 'state/auth_controller.dart';
import 'state/project_controller.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  bool firebaseReady = false;
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
  } catch (e) {
    debugPrint('Firebase no inicializado todavía: $e');
  }

  runApp(PocketStudioApp(firebaseReady: firebaseReady));
}

class PocketStudioApp extends StatelessWidget {
  final bool firebaseReady;
  final AuthBackend? authBackend;

  const PocketStudioApp({
    super.key,
    required this.firebaseReady,
    this.authBackend,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => AuthController(
            authBackend ?? FirebaseAuthBackend(isConfigured: firebaseReady),
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => ProjectController(),
        ),
      ],
      child: MaterialApp(
        title: 'Canlab',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF00C4B4),
            brightness: Brightness.dark,
          ).copyWith(
            primary: const Color(0xFF00C4B4),
            secondary: const Color(0xFF7C4DFF),
            surface: const Color(0xFF0A0A0D),
            surfaceContainerLowest: const Color(0xFF050507),
            surfaceContainerLow: const Color(0xFF09090C),
            surfaceContainer: const Color(0xFF0D0E12),
            surfaceContainerHigh: const Color(0xFF111217),
            surfaceContainerHighest: const Color(0xFF171920),
          ),
          scaffoldBackgroundColor: const Color(0xFF050507),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF0A0A0D),
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
          bottomSheetTheme: const BottomSheetThemeData(
            backgroundColor: Color(0xFF0A0A0D),
          ),
          dialogTheme: const DialogThemeData(
            backgroundColor: Color(0xFF0E0F14),
          ),
        ),
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    return auth.canAccessStudio ? const HomeScreen() : const LoginScreen();
  }
}
