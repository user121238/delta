import 'dart:io';

import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const UserProfile _u7Profile = UserProfile(
  targetWeightJin: 136,
  dailyCalorieBudget: 1900,
  exerciseBonusRatio: 0.5,
  proteinGoalG: 110,
  carbsGoalG: 180,
  fatGoalG: 55,
  budgetConfirmed: true,
  targetWeightConfirmed: true,
);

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

double _wcagContrast(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void _resetView(WidgetTester t) {
  t.view.resetPhysicalSize();
  t.view.resetDevicePixelRatio();
  t.view.resetPadding();
  t.view.resetViewPadding();
  t.view.resetViewInsets();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  setUpAll(_loadProjectFonts);

  for (final kind in ['light', 'dark', 'composer', 'chat']) {
    testWidgets('real button $kind', (t) async {
      final dark = kind == 'dark',
          composer = kind != 'chat',
          kb = kind == 'composer' || kind == 'chat';
      final tmp = Directory.systemTemp.createTempSync('u7_shanlan_');
      final media = MediaStore(tmp);
      final db = (await t.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      addTearDown(() async {
        _resetView(t);
        await t.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = kb ? const Size(320, 568) : const Size(390, 844);
      final style = kb ? DeltaThemeStyle.chestnut : DeltaThemeStyle.shanlan;
      final palette = DeltaPalette.resolve(style: style, isDark: dark);
      setDeltaPalette(style: style, isDark: dark);
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            extensions: [palette],
          ),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: TextScaler.linear(kb ? 1.4 : 1)),
            child: w!,
          ),
          home: Builder(
            builder: (c) => Scaffold(
              body: composer
                  ? Center(
                      child: ElevatedButton(
                        onPressed: () => showRecordComposerSheet(
                          context: c,
                          db: db,
                          media: media,
                          initialDate: '2026-07-15',
                          initialWeightJin: 138.6,
                          onRefresh: () async {},
                          onToast: (_) {},
                        ),
                        child: const Text('open'),
                      ),
                    )
                  : ChatPage(
                      db: db,
                      media: media,
                      entries: const [],
                      messages: const [],
                      profile: _u7Profile,
                      todayDateOverride: '2026-07-15',
                      onOpenAppearance: () {},
                      onRefresh: () async {},
                    ),
            ),
          ),
        ),
      );
      if (composer) {
        await t.tap(find.text('open'));
      }
      await t.pumpAndSettle();
      for (int i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 55)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      final btn = composer
          ? find.byKey(const ValueKey('composer-submit-btn'))
          : find
                .ancestor(
                  of: find.byIcon(Icons.send_rounded),
                  matching: find.byType(InkWell),
                )
                .first;
      if (kb) {
        final field = find.byType(TextField).first;
        await t.tap(field);
        t.view.viewInsets = const FakeViewPadding(bottom: 260);
        await t.pumpAndSettle();
        await t.enterText(field, '早餐牛奶\n全麦面包\n一杯美式');
        await t.pumpAndSettle();
        final rect = t.getRect(btn);
        debugPrint('kind=$kind 3 lines action=$rect field=${t.getRect(field)}');
        expect(rect.bottom, lessThanOrEqualTo(308));
        expect(btn.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        t.view.viewInsets = FakeViewPadding.zero;
        await t.pumpAndSettle();
        expect(btn.hitTestable(), findsOneWidget);
        return;
      }
      expect(btn.hitTestable(), findsOneWidget);
      final material = t.widget<Material>(
        find.descendant(of: btn, matching: find.byType(Material)).first,
      );
      final label = t.widget<RichText>(
        find.descendant(of: btn, matching: find.byType(RichText)).first,
      );
      final textStyle = label.text.style!;
      final fg = textStyle.color!;
      final bg = material.color!;
      final ratio = _wcagContrast(Color.alphaBlend(fg, bg), bg);
      debugPrint(
        'kind=$kind label=${label.text.toPlainText()} size=${textStyle.fontSize} fg=${fg.toARGB32().toRadixString(16)} bg=${bg.toARGB32().toRadixString(16)} ratio=$ratio',
      );
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(ratio, greaterThanOrEqualTo(4.5));
    });
  }
}
