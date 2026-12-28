import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('showUndoToast auto-dismisses even with SnackBarAction',
      (tester) async {
    var undone = 0;
    setDeltaPalette(style: DeltaThemeStyle.shanlan, isDark: false);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          extensions: const [DeltaPalette.shanlanLight],
        ),
        home: DeltaPrefsScope(
          themeStyle: DeltaThemeStyle.shanlan,
          isDark: false,
          weightUnit: 'jin',
          fontScale: 1.0,
          child: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showUndoToast(
                      ctx,
                      '已将「午餐」移入回收站',
                      duration: const Duration(seconds: 3),
                      onUndo: () => undone++,
                    ),
                    child: const Text('delete'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // 1. Auto-dismiss test
    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    expect(find.text('已将「午餐」移入回收站'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('已将「午餐」移入回收站'), findsNothing);
    expect(undone, 0);

    // 2. Undo tap test
    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('已将「午餐」移入回收站'), findsNothing);
  });
}
