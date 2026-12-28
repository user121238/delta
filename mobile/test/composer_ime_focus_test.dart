import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets(
    'Record composer keeps EditableText mounted and focused across IME open/close',
    (tester) async {
      final tmp = Directory.systemTemp.createTempSync('delta_composer_ime_');
      final db =
          await tester.runAsync(() => AppDb.openAt(p.join(tmp.path, 'd.db')));
      final media = MediaStore(Directory(p.join(tmp.path, 'media')));
      addTearDown(() async {
        await tester.runAsync(() => db!.db.close());
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final viewInsets = ValueNotifier<EdgeInsets>(EdgeInsets.zero);
      addTearDown(viewInsets.dispose);

      final textInputMethods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.textInput, (call) async {
        textInputMethods.add(call.method);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.textInput, null);
      });

      setDeltaPalette(style: DeltaThemeStyle.shanlan, isDark: false);
      const palette = DeltaPalette.shanlanLight;

      await tester.pumpWidget(
        ValueListenableBuilder<EdgeInsets>(
          valueListenable: viewInsets,
          builder: (_, insets, _) => MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              extensions: const [palette],
            ),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                size: const Size(390, 844),
                viewInsets: insets,
              ),
              child: child ?? const SizedBox.shrink(),
            ),
            home: DeltaPrefsScope(
              themeStyle: DeltaThemeStyle.shanlan,
              isDark: false,
              weightUnit: 'jin',
              fontScale: 1.0,
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showRecordComposerSheet(
                        context: ctx,
                        db: db!,
                        media: media,
                        initialDate: '2026-12-28',
                        initialWeightJin: 140.0,
                        onRefresh: () async {},
                        onToast: (_) {},
                      ),
                      child: const Text('打开记一笔'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开记一笔'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      final fieldFinder = find.descendant(
        of: find.byKey(const ValueKey('composer-ai-textfield')),
        matching: find.byType(EditableText),
      );
      expect(fieldFinder, findsOneWidget);
      final beforeState = tester.state<EditableTextState>(fieldFinder);

      await tester.tap(find.byKey(const ValueKey('composer-ai-textfield')));
      await tester.pump();
      expect(beforeState.widget.focusNode.hasFocus, isTrue);

      // Simulate Android soft keyboard opening (banner collapses: true -> false)
      viewInsets.value = const EdgeInsets.only(bottom: 320);
      await tester.pumpAndSettle();

      final whileOpenState = tester.state<EditableTextState>(fieldFinder);
      expect(
        identical(whileOpenState, beforeState),
        isTrue,
        reason: 'Banner collapse must not unmount EditableTextState',
      );
      expect(whileOpenState.widget.focusNode.hasFocus, isTrue);

      await tester.enterText(
        find.byKey(const ValueKey('composer-ai-textfield')),
        '午饭 鸡胸肉沙拉',
      );
      await tester.pump();

      // Simulate keyboard dismissed via system back while FocusNode stays focused
      viewInsets.value = EdgeInsets.zero;
      await tester.pumpAndSettle();
      expect(identical(tester.state<EditableTextState>(fieldFinder), beforeState),
          isTrue);
      expect(find.text('午饭 鸡胸肉沙拉'), findsOneWidget);

      // Tapping the docked text field while already focused must explicitly call TextInput.show
      textInputMethods.clear();
      await tester.tap(find.byKey(const ValueKey('composer-entry-text')));
      await tester.pump();
      expect(textInputMethods, contains('TextInput.show'));
      expect(tester.takeException(), isNull);
    },
  );
}
