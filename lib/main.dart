import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'state/project_controller.dart';
import 'ui/home_screen.dart';

void main() {
  runApp(const PocketStudioApp());
}

class PocketStudioApp extends StatelessWidget {
  const PocketStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ProjectController(),
      child: MaterialApp(
        title: 'Pocket Studio',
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
            surface: const Color(0xFF15181E),
          ),
          scaffoldBackgroundColor: const Color(0xFF101318),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF15181E),
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
        ),
        home: const HomeScreen(),
      ),
    );
  }
}
