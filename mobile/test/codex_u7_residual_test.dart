import 'package:delta_mobile/ui/settings/settings_shared.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
}

void main() {
  for (final palette in [DeltaPalette.shanlanLight, DeltaPalette.shanlanDark]) {
    testWidgets(
      'font scale sheet Apply button ${palette.isDark ? 'dark' : 'light'}',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: palette.isDark ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        showFontScalePickerSheet(ctx, currentScale: 1.0),
                    child: const Text('open-font-picker'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open-font-picker'));
        await t.pumpAndSettle();
        final button = find.widgetWithText(FilledButton, '应用');
        expect(button.hitTestable(), findsOneWidget);
        final material = t.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        );
        final rich = t.widget<RichText>(
          find.descendant(of: button, matching: find.byType(RichText)).first,
        );
        final fg = rich.text.style!.color!;
        final bg = material.color!;
        final ratio = contrast(Color.alphaBlend(fg, bg), bg);
        // ignore: avoid_print
        print(
          'SETTINGS_APPLY dark=${palette.isDark} fg=${fg.toARGB32().toRadixString(16)} bg=${bg.toARGB32().toRadixString(16)} ratio=$ratio size=${rich.text.style!.fontSize}',
        );
        expect(ratio, greaterThanOrEqualTo(4.5));
      },
    );
  }
}
