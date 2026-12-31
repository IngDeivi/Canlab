import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/lyrics.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/storage/project_storage.dart';
import 'package:pocket_studio/ui/home_screen.dart';
import 'package:provider/provider.dart';

class _FakeAuthBackend implements AuthBackend {
  final _ctrl = StreamController<AuthUser?>.broadcast();

  @override
  bool get isConfigured => false;

  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get authStateChanges => _ctrl.stream;

  @override
  Future<AuthUser?> signInWithGoogle() async => null;

  @override
  Future<void> signOut() async {}

  Future<void> dispose() => _ctrl.close();
}

void main() {
  test('decodeLyricsBytes handles UTF-8 BOM, Latin-1, CRLF, and invalid files',
      () {
    // UTF-8 with BOM + Spanish accents + CRLF
    final utf8Bytes = Uint8List.fromList([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode('Canción de prueba\r\nSegunda línea\rTercera'),
    ]);
    expect(
      decodeLyricsBytes(utf8Bytes),
      'Canción de prueba\nSegunda línea\nTercera',
    );

    // Latin-1 fallback ("Canción")
    final latinBytes = Uint8List.fromList(latin1.encode('Canción ñandú'));
    expect(decodeLyricsBytes(latinBytes), 'Canción ñandú');

    // Binary NUL rejected
    expect(
      () => decodeLyricsBytes(Uint8List.fromList([0x41, 0x00, 0x42])),
      throwsA(isA<FormatException>()),
    );

    // Oversized >1MB rejected
    expect(
      () => decodeLyricsBytes(Uint8List(kMaxLyricsFileBytes + 1)..fillRange(0, kMaxLyricsFileBytes + 1, 0x41)),
      throwsA(isA<FormatException>()),
    );
  });

  test('parseLrcLines and activeLrcLineIndex parse timestamps correctly', () {
    const raw = '''
[ti:Mi Canción]
[00:05.50]Primera línea
[00:12:200][00:20.00]Coro repetido
''';
    final lines = parseLrcLines(raw);
    expect(lines.length, 3);
    expect(lines[0].timeSec, closeTo(5.5, 1e-6));
    expect(lines[0].text, 'Primera línea');
    expect(lines[1].timeSec, closeTo(12.2, 1e-6));
    expect(lines[1].text, 'Coro repetido');
    expect(lines[2].timeSec, closeTo(20.0, 1e-6));

    expect(activeLrcLineIndex(lines, 0.0), -1);
    expect(activeLrcLineIndex(lines, 6.0), 0);
    expect(activeLrcLineIndex(lines, 15.0), 1);
    expect(activeLrcLineIndex(lines, 25.0), 2);

    // Plain text has no LRC lines
    expect(parseLrcLines('Solo texto plano\nSin marcas'), isEmpty);
  });

  test('ProjectController.importLyrics handles success, cancel, and error',
      () async {
    final ctrl = ProjectController(initializeAudio: false);
    expect(ctrl.hasLyrics, isFalse);

    final errCancel = await ctrl.importLyrics(pickBytes: () async => null);
    expect(errCancel, isNull);
    expect(ctrl.hasLyrics, isFalse);

    final errOk = await ctrl.importLyrics(
      pickBytes: () async => Uint8List.fromList(utf8.encode('Hola mundo\nCoro')),
    );
    expect(errOk, isNull);
    expect(ctrl.hasLyrics, isTrue);
    expect(ctrl.lyrics, 'Hola mundo\nCoro');
    expect(ctrl.hasUnsavedChanges, isTrue);

    final errBad = await ctrl.importLyrics(
      pickBytes: () async => Uint8List.fromList([0x50, 0x00, 0x4B]),
    );
    expect(errBad, isNotNull);
    expect(ctrl.lyrics, 'Hola mundo\nCoro');

    ctrl.clearLyrics();
    expect(ctrl.hasLyrics, isFalse);

    ctrl.dispose();
  });

  test('LocalProjectStorage persists lyrics and handles legacy projects',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('canlab_lyrics_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });
    final storage = LocalProjectStorage(rootDirProvider: () async => tempRoot);

    final project = const Project(
      id: 'proj_lyr',
      name: 'Tema con Letra',
      lyrics: '[00:00.00]Verso 1\n[00:08.00]Verso 2',
    );
    await storage.saveProject(project);
    final loaded = await storage.loadProject('proj_lyr');
    expect(loaded.lyrics, '[00:00.00]Verso 1\n[00:08.00]Verso 2');

    // Legacy project.json without lyrics field
    final legacyDir = Directory('${tempRoot.path}/canlab_projects/proj_old');
    await legacyDir.create(recursive: true);
    await File('${legacyDir.path}/project.json').writeAsString(jsonEncode({
      'id': 'proj_old',
      'name': 'Antiguo',
      'tracks': [],
    }));
    final legacy = await storage.loadProject('proj_old');
    expect(legacy.lyrics, '');
  });

  testWidgets(
      'LyricsPanel on 360x640 opens, edits LRC, seeks on tap, expands, and closes',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: ctrl),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Open docked lyrics panel from transport button
    await tester.tap(find.byTooltip('Letra de la canción'));
    await tester.pumpAndSettle();
    expect(find.text('Sin letra todavía'), findsOneWidget);
    // Transport buttons stay visible while lyrics are open
    expect(find.byTooltip('Grabar'), findsOneWidget);
    expect(find.byTooltip('Reproducir'), findsOneWidget);

    // Switch to editor and enter LRC text
    await tester.tap(find.text('Escribir letra'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '[00:00.00]Primera línea\n[00:10.00]Segunda línea',
    );
    await tester.pumpAndSettle();

    // Switch back to read mode -> LRC badge and seekable lines appear
    await tester.tap(find.byTooltip('Modo lectura'));
    await tester.pumpAndSettle();
    expect(find.text('LRC'), findsOneWidget);
    expect(find.text('Primera línea'), findsOneWidget);
    expect(find.text('Segunda línea'), findsOneWidget);

    // Tap second line -> seeks playhead to 10s
    await tester.tap(find.text('Segunda línea'));
    await tester.pumpAndSettle();
    expect(ctrl.playheadSample, 10 * kSampleRate);

    // Expand then close panel
    await tester.tap(find.byTooltip('Ampliar letra'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Compactar letra'), findsOneWidget);

    await tester.tap(find.byTooltip('Cerrar letra'));
    await tester.pumpAndSettle();
    expect(find.text('Segunda línea'), findsNothing);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
