import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/presets.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/storage/custom_presets_storage.dart';
import 'package:pocket_studio/ui/fx_sheet.dart';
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
  test('CustomFxPresetsStorage round-trips custom presets', () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('canlab_presets_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });
    final storage = CustomFxPresetsStorage(rootDirProvider: () async => tempRoot);

    expect(await storage.loadPresets(), isEmpty);

    await storage.savePresets([
      const FxPreset(
        'Voz Trap',
        TrackFx(hpfOn: true, hpfFreq: 135.0, reverbOn: true, reverbMix: 0.3),
        isCustom: true,
      ),
      const FxPreset(
        'Podcast',
        TrackFx(compOn: true, compRatio: 4.5, eqOn: true, lowGainDb: 2.0),
        isCustom: true,
      ),
    ]);

    final loaded = await storage.loadPresets();
    expect(loaded.length, 2);
    expect(loaded[0].name, 'Voz Trap');
    expect(loaded[0].isCustom, isTrue);
    expect(loaded[0].fx.hpfOn, isTrue);
    expect(loaded[0].fx.hpfFreq, closeTo(135.0, 1e-6));
    expect(loaded[0].fx.reverbMix, closeTo(0.3, 1e-6));
    expect(loaded[1].name, 'Podcast');
    expect(loaded[1].fx.compRatio, closeTo(4.5, 1e-6));
  });

  test('ProjectController saves, overwrites case-insensitively, and deletes custom presets',
      () async {
    final ctrl = ProjectController(initializeAudio: false);

    final first = await ctrl.saveCustomFxPreset(
      'Mi Voz',
      const TrackFx(hpfOn: true, hpfFreq: 100.0),
    );
    expect(first.isCustom, isTrue);
    expect(ctrl.customFxPresets.length, 1);

    // Same name (different case) overwrites in place
    await ctrl.saveCustomFxPreset(
      'mi voz',
      const TrackFx(hpfOn: true, hpfFreq: 150.0, eqOn: true),
    );
    expect(ctrl.customFxPresets.length, 1);
    expect(ctrl.customFxPresets.single.fx.hpfFreq, 150.0);
    expect(ctrl.customFxPresets.single.fx.eqOn, isTrue);

    await ctrl.deleteCustomFxPreset('MI VOZ');
    expect(ctrl.customFxPresets, isEmpty);

    ctrl.dispose();
  });

  testWidgets(
      'FxSheet on 360x640 offers Personalizado, saves named preset, applies, and deletes it',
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

    // Open Track FX sheet
    await tester.tap(find.text('FX').first);
    await tester.pumpAndSettle();

    // Select "Personalizado" from preset dropdown
    await tester.tap(find.byKey(const Key('fx_preset_dropdown')));
    await tester.pumpAndSettle();
    expect(find.text('Personalizado'), findsWidgets);
    await tester.tap(find.text('Personalizado').last);
    await tester.pumpAndSettle();

    // Enable HPF and EQ
    final switches = find.descendant(
      of: find.byType(FxSheet),
      matching: find.byType(Switch),
    );
    await tester.tap(switches.at(0)); // HPF
    await tester.pumpAndSettle();
    await tester.tap(switches.at(1)); // EQ
    await tester.pumpAndSettle();
    expect(ctrl.tracks.first.fx.hpfOn, isTrue);
    expect(ctrl.tracks.first.fx.eqOn, isTrue);

    // Scroll to save button at bottom of FxSheet controls list
    final listFinder = find.descendant(
      of: find.byType(FxSheet),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Guardar configuración como preset'),
      250,
      scrollable: listFinder.first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar configuración como preset'));
    await tester.pumpAndSettle();

    // Reject reserved built-in name
    await tester.enterText(find.byType(TextField), 'Voz limpia');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Elige un nombre distinto a los presets de fábrica.'),
      findsOneWidget,
    );

    // Enter valid custom name and save
    await tester.enterText(find.byType(TextField), 'Mi Voz Trap');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(ctrl.customFxPresets.length, 1);
    expect(ctrl.customFxPresets.single.name, 'Mi Voz Trap');
    expect(find.text('Preset "Mi Voz Trap" guardado en la lista.'), findsOneWidget);

    // Reset FX, then scroll back up and apply "Mi Voz Trap"
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(ctrl.tracks.first.fx.hpfOn, isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const Key('fx_preset_dropdown')),
      -250,
      scrollable: listFinder.first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fx_preset_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mi Voz Trap').last);
    await tester.pumpAndSettle();
    expect(ctrl.tracks.first.fx.hpfOn, isTrue);
    expect(ctrl.tracks.first.fx.eqOn, isTrue);

    // Delete selected custom preset
    await tester.tap(find.byTooltip('Eliminar preset personalizado'));
    await tester.pumpAndSettle();
    expect(ctrl.customFxPresets, isEmpty);
    expect(find.text('Personalizado'), findsOneWidget);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
