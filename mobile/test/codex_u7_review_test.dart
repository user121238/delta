import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';

import 'package:delta_mobile/ui/chat_page.dart';

import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String docPath;
  _FakePathProvider(this.docPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docPath;
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  String reason = 'condition timed out',
  int maxTries = 80,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 35));
    if (condition()) return;
  }
  fail(reason);
}

Future<void> _loadProjectFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loaded = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        loaded = true;
      }
    }
    if (loaded) await loader.load();
  }

  final root = Directory.current.path.endsWith('mobile')
      ? Directory.current.path
      : '${Directory.current.path}/mobile';
  await load('MiSans', [
    '$root/assets/fonts/MiSans-Regular.ttf',
    '$root/assets/fonts/MiSans-Semibold.ttf',
  ]);
  await load('Inter', [
    '$root/assets/fonts/Inter-Regular.ttf',
    '$root/assets/fonts/Inter-Medium.ttf',
    '$root/assets/fonts/Inter-SemiBold.ttf',
    '$root/assets/fonts/Inter-Bold.ttf',
  ]);
  await load('JetBrainsMonoDigits', [
    '$root/assets/fonts/JetBrainsMonoDigits-Regular.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-Medium.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-SemiBold.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-Bold.ttf',
  ]);
}

Finder keyOf(String name) => find.byKey(ValueKey(name));
Future<void> boot(WidgetTester t, String mode, Size size) async {
  final tmp = Directory.systemTemp.createTempSync('u7_codex_');
  final path = p.join(tmp.path, 'delta.db');
  final prev = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _FakePathProvider(tmp.path);
  addTearDown(() async {
    PathProviderPlatform.instance = prev;
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.view.resetViewInsets();
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      debugPrint('temp database pending release');
    }
  });
  await t.runAsync(() async {
    final db = await AppDb.openAt(path, factory: databaseFactoryFfi);
    await db.saveOnboardingCompleted(true);
    await db.saveUiModeSetting(mode);
    await db.saveDailyPoemEnabled(false);
    await db.saveThemeStyleSetting('chestnut');
    await db.saveThemeModeSetting('light');
    final date = localTodayIso();
    await db.upsertDailyWeather(
      DailyWeather(
        date: date,
        condition: WeatherConditions.sunny,
        label: '晴',
        tempCurrent: 24,
        isManual: true,
        updatedAt: DateTime.now().toIso8601String(),
      ),
    );
    await db.db.close();
  });
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  await t.pumpWidget(const DeltaApp());
  await _waitUntil(
    t,
    () =>
        keyOf('delta-nav-tab-review').evaluate().isNotEmpty &&
        find
            .byType(CircularProgressIndicator, skipOffstage: false)
            .evaluate()
            .isEmpty,
  );
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 180)),
  );
  await t.pumpAndSettle();
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await t.pump(const Duration(seconds: 11));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  setUpAll(_loadProjectFonts);
  for (final mode in [UiModes.full, UiModes.lite]) {
    testWidgets('header hit boxes $mode', (t) async {
      await boot(t, mode, const Size(390, 844));
      final dt = DateTime.parse(localTodayIso());
      final title = find
          .textContaining('${dt.month}月${dt.day}日')
          .hitTestable()
          .first;
      final weather = find.textContaining('°').hitTestable().first;
      final dateInk = find
          .ancestor(of: title, matching: find.byType(InkWell))
          .first;
      final weatherInk = find
          .ancestor(
            of: weather,
            matching: find.byType(
              mode == UiModes.lite ? InkWell : GestureDetector,
            ),
          )
          .first;
      final hs = [
        for (final target in [dateInk, weatherInk]) t.getSize(target),
      ];
      for (final target in [dateInk, weatherInk]) {
        expect(target.hitTestable(), findsOneWidget);
      }
      debugPrint(
        'MODE=$mode date=${hs[0]} weather=${hs[1]} label=${t.widget<Text>(weather).data}',
      );
      await end(t);
      expect(
        hs.map((s) => s.shortestSide),
        everyElement(greaterThanOrEqualTo(44)),
      );
    });
    testWidgets('actual review draft resize $mode', (t) async {
      await boot(t, mode, const Size(819, 660));
      await t.tap(keyOf('delta-nav-tab-review'));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 180)),
      );
      await t.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(ChatPage),
        matching: find.byType(TextField),
      );
      String value() => t.widget<TextField>(field).controller!.text;
      await t.enterText(field, '明天继续复盘123');
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 180)),
      );
      await t.pumpAndSettle();
      expect(value(), '明天继续复盘123');
      t.view.physicalSize = const Size(820, 660);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 180)),
      );
      await t.pumpAndSettle();
      expect(find.byType(DeltaBottomNavBar), findsNothing);
      expect(
        t.widget<DeltaTopNavBar>(find.byType(DeltaTopNavBar)).activeTab,
        DeltaNavTab.review,
      );
      final wide = value();
      t.view.physicalSize = const Size(819, 660);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 180)),
      );
      await t.pumpAndSettle();
      expect(find.byType(DeltaTopNavBar), findsNothing);
      expect(
        t.widget<DeltaBottomNavBar>(find.byType(DeltaBottomNavBar)).activeTab,
        DeltaNavTab.review,
      );
      final back = value();
      debugPrint('MODE=$mode review draft 819->820=[$wide] back=[$back]');
      await end(t);
      expect([wide, back], everyElement('明天继续复盘123'));
    });
  }
}
