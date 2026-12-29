import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/exporter.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AudioExporter.encodeWavToMp3 invokes native channel and cleans temp files',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('pocket_mp3_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    const channel = MethodChannel('pocket_studio/encoder');
    final fakeMp3Bytes = Uint8List.fromList([0xFF, 0xFB, 0x90, 0x64, 0x01, 0x02]);
    Map<dynamic, dynamic>? receivedArgs;
    String? tempWavPath;
    String? tempMp3Path;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'encodeWavToMp3');
      receivedArgs = call.arguments as Map<dynamic, dynamic>;
      tempWavPath = receivedArgs!['wavPath'] as String;
      tempMp3Path = receivedArgs!['mp3Path'] as String;
      expect(await File(tempWavPath!).exists(), isTrue);
      await File(tempMp3Path!).writeAsBytes(fakeMp3Bytes, flush: true);
      return {'path': tempMp3Path};
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final exporter = AudioExporter(tempDirProvider: () async => tempDir);
    final result = await exporter.encodeWavToMp3(
      Uint8List.fromList([1, 2, 3, 4]),
      bitrateKbps: 320,
    );

    expect(receivedArgs?['bitrateKbps'], 320);
    expect(result, fakeMp3Bytes);
    expect(await File(tempWavPath!).exists(), isFalse);
    expect(await File(tempMp3Path!).exists(), isFalse);
  });

  testWidgets('HomeScreen export sheet switches between WAV and MP3 bitrates',
      (tester) async {
    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);
    final samples = Float32List(44100);
    ctrl.addTrack(
      name: 'Voz',
      clips: [Clip(id: 'c1', name: 'Toma 1', samples: samples, startSample: 0)],
    );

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

    await tester.tap(find.byIcon(Icons.file_download_outlined));
    await tester.pumpAndSettle();

    expect(find.text('WAV'), findsOneWidget);
    expect(find.text('MP3'), findsOneWidget);
    expect(find.text('Exportar mezcla (WAV 16-bit)'), findsOneWidget);
    expect(find.text('Enviar mezcla.wav a otra app'), findsOneWidget);

    await tester.tap(find.text('MP3'));
    await tester.pumpAndSettle();

    expect(find.text('Exportar mezcla (MP3 · 192 kbps)'), findsOneWidget);
    expect(find.text('128 kbps'), findsOneWidget);
    expect(find.text('192 kbps'), findsOneWidget);
    expect(find.text('320 kbps'), findsOneWidget);
    expect(find.text('Enviar mezcla.mp3 a otra app'), findsOneWidget);

    await tester.tap(find.text('320 kbps'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar mezcla (MP3 · 320 kbps)'), findsOneWidget);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
