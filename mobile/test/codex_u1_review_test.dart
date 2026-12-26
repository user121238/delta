import 'package:delta_mobile/models/voice_persona.dart';
import 'dart:io';
import 'dart:ui' show SemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String docPath;
  _FakePathProvider(this.docPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docPath;
}

Future<void> _pumpDb(WidgetTester tester, {int ticks = 8}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  for (final wide in [false, true]) {
    testWidgets('navigation exposes accessibility tap wide=$wide', (
      tester,
    ) async {
      tester.view.physicalSize = Size(wide ? 1024 : 390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: wide
                ? DeltaTopNavBar(
                    activeTab: DeltaNavTab.today,
                    onSelectTab: (_) {},
                    onTapRecord: () {},
                  )
                : DeltaBottomNavBar(
                    activeTab: DeltaNavTab.today,
                    onSelectTab: (_) {},
                    onTapRecord: () {},
                  ),
          ),
        ),
      );
      final results = <String, bool>{};
      for (final tab in DeltaNavTab.values) {
        final node = tester.getSemantics(
          find.byKey(ValueKey('delta-${wide ? 'top' : 'nav'}-tab-${tab.name}')),
        );
        results[tab.name] = node.getSemanticsData().hasAction(
          SemanticsAction.tap,
        );
      }
      print('wide=$wide semantics tap=$results');
      expect(results.values.every((v) => v), isTrue);
    });
  }
  testWidgets('wide navigation fits at breakpoint and 1.4x text', (t) async {
    t.view.physicalSize = const Size(820, 660);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(820, 660),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(
            body: DeltaTopNavBar(
              activeTab: DeltaNavTab.today,
              modeLabel: '轻量版',
              onSelectTab: (_) {},
              onTapRecord: () {},
            ),
          ),
        ),
      ),
    );
    final err = t.takeException();
    print('wide layout: $err');
    expect(err, isNull);
  });
  testWidgets('wide navigation fits at breakpoint and 1.5x text', (t) async {
    t.view.physicalSize = const Size(820, 660);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(820, 660),
            textScaler: TextScaler.linear(1.5),
          ),
          child: Scaffold(
            body: DeltaTopNavBar(
              activeTab: DeltaNavTab.today,
              modeLabel: '轻量版',
              onSelectTab: (_) {},
              onTapRecord: () {},
            ),
          ),
        ),
      ),
    );
    final err = t.takeException();
    print('wide layout: $err');
    expect(err, isNull);
  });
  for (final mode in [UiModes.full, UiModes.lite]) {
    testWidgets('review input above software keyboard mode=$mode', (
      tester,
    ) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_u1_key_');
      final origProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmpDir.path);
      addTearDown(() {
        PathProviderPlatform.instance = origProvider;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final seedDb = (await tester.runAsync(
        () => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ),
      ))!;
      await tester.runAsync(() async {
        await seedDb.saveOnboardingCompleted(true);
        await seedDb.saveUiModeSetting(mode);
        await seedDb.saveProfile(const UserProfile());
        await seedDb.db.close();
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const DeltaApp());
      final tab = find.byKey(const ValueKey('delta-nav-tab-review'));
      for (int i = 0; i < 80 && tab.evaluate().isEmpty; i++) {
        await _pumpDb(tester, ticks: 1);
      }
      await _pumpDb(tester, ticks: 14);
      await tester.tap(tab);
      await _pumpDb(tester, ticks: 8);
      final field = find.byType(TextField).last;
      expect(find.byKey(const ValueKey('local-review-panel')), findsOneWidget);
      await tester.showKeyboard(field);
      await tester.enterText(field, 'draft');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await _pumpDb(tester, ticks: 8);
      final y = tester.getBottomLeft(field).dy;
      print('keyboard mode=$mode inputBottom=$y keyboardTop=544');
      expect(y, lessThanOrEqualTo(544));
    });
  }
}
