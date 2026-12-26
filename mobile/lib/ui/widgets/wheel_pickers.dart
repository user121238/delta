import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'delta_theme.dart';

/// Shared warm-oatmeal modal bottom sheet shell with drag handle, rounded top corners,
/// and `DeltaPalette.of(context)` theming.
Future<T?> showDeltaBottomSheet<T>({
  required BuildContext context,
  bool isScrollControlled = true,
  double? topRadius,
  EdgeInsets padding = const EdgeInsets.fromLTRB(20, 14, 20, 20),
  required WidgetBuilder builder,
}) {
  final palette = DeltaPalette.of(context);
  final effectiveRadius = topRadius ?? palette.cardRadius;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: palette.card,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(effectiveRadius)),
    ),
    builder: (ctx) {
      final sheetPalette = DeltaPalette.of(ctx);
      final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
      return SafeArea(
        top: false,
        bottom: bottomInset == 0,
        child: Padding(
          padding: padding.copyWith(
            bottom: bottomInset > 0 ? padding.bottom + bottomInset : padding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: sheetPalette.hairline,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Flexible(child: builder(ctx)),
            ],
          ),
        ),
      );
    },
  );
}

Future<int?> showIosIntWheelPicker(
  BuildContext context, {
  required String title,
  required int initialValue,
  required int min,
  required int max,
  int step = 1,
  required String unit,
  bool initialKeyboardMode = false,
}) {
  return showDeltaBottomSheet<int>(
    context: context,
    builder: (_) => _IosIntWheelSheet(
      title: title,
      initialValue: initialValue,
      min: min,
      max: max,
      step: step,
      unit: unit,
      initialKeyboardMode: initialKeyboardMode,
    ),
  );
}

Future<double?> showIosDecimalWheelPicker(
  BuildContext context, {
  required String title,
  required double initialValue,
  required int minWhole,
  required int maxWhole,
  required String unit,
  List<int> decimals = const [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  bool initialKeyboardMode = false,
}) {
  return showDeltaBottomSheet<double>(
    context: context,
    builder: (_) => _IosDecimalWheelSheet(
      title: title,
      initialValue: initialValue,
      minWhole: minWhole,
      maxWhole: maxWhole,
      unit: unit,
      decimals: decimals,
      initialKeyboardMode: initialKeyboardMode,
    ),
  );
}

class _IosIntWheelSheet extends StatefulWidget {
  final String title;
  final int initialValue;
  final int min;
  final int max;
  final int step;
  final String unit;
  final bool initialKeyboardMode;

  const _IosIntWheelSheet({
    required this.title,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.unit,
    this.initialKeyboardMode = false,
  });

  @override
  State<_IosIntWheelSheet> createState() => _IosIntWheelSheetState();
}

class _IosIntWheelSheetState extends State<_IosIntWheelSheet> {
  late final List<int> _values;
  late final FixedExtentScrollController _ctrl;
  late final TextEditingController _numCtrl;
  late int _selectedIdx;
  bool _keyboardMode = false;

  @override
  void initState() {
    super.initState();
    _values = [
      for (var v = widget.min; v <= widget.max; v += widget.step) v,
    ];
    final clamped = widget.initialValue.clamp(widget.min, widget.max);
    if (!_values.contains(clamped)) {
      _values
        ..add(clamped)
        ..sort();
    }
    _selectedIdx = _values.indexOf(clamped);
    _ctrl = FixedExtentScrollController(initialItem: _selectedIdx);
    _numCtrl = TextEditingController(text: '${_values[_selectedIdx]}');
    _keyboardMode = widget.initialKeyboardMode;
    if (_keyboardMode) {
      _numCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _numCtrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_keyboardMode) {
      final parsed = int.tryParse(_numCtrl.text.trim()) ??
          double.tryParse(_numCtrl.text.trim())?.round();
      final out = (parsed ?? _values[_selectedIdx]).clamp(widget.min, widget.max);
      Navigator.of(context).pop(out);
      return;
    }
    Navigator.of(context).pop(_values[_selectedIdx]);
  }

  void _toggleKeyboardMode() {
    setState(() {
      if (!_keyboardMode) {
        _numCtrl.text = '${_values[_selectedIdx]}';
        _numCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _numCtrl.text.length,
        );
        _keyboardMode = true;
      } else {
        final parsed = int.tryParse(_numCtrl.text.trim()) ??
            double.tryParse(_numCtrl.text.trim())?.round();
        if (parsed != null) {
          final clamped = parsed.clamp(widget.min, widget.max);
          if (!_values.contains(clamped)) {
            _values
              ..add(clamped)
              ..sort();
          }
          _selectedIdx = _values.indexOf(clamped);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_ctrl.hasClients) _ctrl.jumpToItem(_selectedIdx);
          });
        }
        _keyboardMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return _IosWheelContainer(
      title: widget.title,
      keyboardMode: _keyboardMode,
      onToggleKeyboard: _toggleKeyboardMode,
      onConfirm: _confirm,
      child: _keyboardMode
          ? _IosWheelKeyboardInput(
              controller: _numCtrl,
              unit: widget.unit,
              decimal: false,
              onSubmitted: _confirm,
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                CupertinoPicker(
                  scrollController: _ctrl,
                  itemExtent: 40,
                  useMagnifier: true,
                  magnification: 1.06,
                  squeeze: 1.15,
                  selectionOverlay: const SizedBox.shrink(),
                  onSelectedItemChanged: (idx) => setState(() => _selectedIdx = idx),
                  children: [
                    for (final v in _values)
                      Center(
                        child: Text(
                          '$v ${widget.unit}',
                          style: TextStyle(
                            fontFamily: kAppFontFamily,
                            fontFamilyFallback: kAppFontFallback,
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: palette.ink,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _IosDecimalWheelSheet extends StatefulWidget {
  final String title;
  final double initialValue;
  final int minWhole;
  final int maxWhole;
  final String unit;
  final List<int> decimals;
  final bool initialKeyboardMode;

  const _IosDecimalWheelSheet({
    required this.title,
    required this.initialValue,
    required this.minWhole,
    required this.maxWhole,
    required this.unit,
    required this.decimals,
    this.initialKeyboardMode = false,
  });

  @override
  State<_IosDecimalWheelSheet> createState() => _IosDecimalWheelSheetState();
}

class _IosDecimalWheelSheetState extends State<_IosDecimalWheelSheet> {
  late final FixedExtentScrollController _wholeCtrl;
  late final FixedExtentScrollController _decCtrl;
  late final TextEditingController _numCtrl;
  late int _wholeIdx;
  late int _decIdx;
  bool _keyboardMode = false;

  void _syncIndicesFromValue(double v) {
    final clamped = v.clamp(
      widget.minWhole.toDouble(),
      widget.maxWhole + (widget.decimals.last / 10.0),
    );
    var whole = clamped.floor();
    var decDigit = ((clamped - whole) * 10).round();
    if (decDigit >= 10) {
      whole = (whole + 1).clamp(widget.minWhole, widget.maxWhole);
      decDigit = 0;
    }
    _wholeIdx = (whole - widget.minWhole).clamp(0, widget.maxWhole - widget.minWhole);
    var bestDecIdx = 0;
    var bestDiff = 99;
    for (var i = 0; i < widget.decimals.length; i++) {
      final d = (widget.decimals[i] - decDigit).abs();
      if (d < bestDiff) {
        bestDiff = d;
        bestDecIdx = i;
      }
    }
    _decIdx = bestDecIdx;
  }

  double get _currentWheelValue {
    final whole = widget.minWhole + _wholeIdx;
    final dec = widget.decimals[_decIdx];
    return double.parse('$whole.$dec');
  }

  @override
  void initState() {
    super.initState();
    _syncIndicesFromValue(widget.initialValue);
    _wholeCtrl = FixedExtentScrollController(initialItem: _wholeIdx);
    _decCtrl = FixedExtentScrollController(initialItem: _decIdx);
    _numCtrl = TextEditingController(
      text: widget.initialValue.toStringAsFixed(1),
    );
    _keyboardMode = widget.initialKeyboardMode;
    if (_keyboardMode) {
      _numCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _numCtrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _wholeCtrl.dispose();
    _decCtrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_keyboardMode) {
      final parsed = double.tryParse(_numCtrl.text.trim());
      if (parsed != null) {
        final maxAllowed = widget.maxWhole + 0.99;
        final out = parsed.clamp(widget.minWhole.toDouble(), maxAllowed);
        Navigator.of(context).pop(double.parse(out.toStringAsFixed(2)));
        return;
      }
    }
    Navigator.of(context).pop(_currentWheelValue);
  }

  void _toggleKeyboardMode() {
    setState(() {
      if (!_keyboardMode) {
        _numCtrl.text = _currentWheelValue.toStringAsFixed(1);
        _numCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _numCtrl.text.length,
        );
        _keyboardMode = true;
      } else {
        final parsed = double.tryParse(_numCtrl.text.trim());
        if (parsed != null) {
          _syncIndicesFromValue(parsed);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_wholeCtrl.hasClients) _wholeCtrl.jumpToItem(_wholeIdx);
            if (_decCtrl.hasClients) _decCtrl.jumpToItem(_decIdx);
          });
        }
        _keyboardMode = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final wholeCount = widget.maxWhole - widget.minWhole + 1;
    return _IosWheelContainer(
      title: widget.title,
      keyboardMode: _keyboardMode,
      onToggleKeyboard: _toggleKeyboardMode,
      onConfirm: _confirm,
      child: _keyboardMode
          ? _IosWheelKeyboardInput(
              controller: _numCtrl,
              unit: widget.unit,
              decimal: true,
              onSubmitted: _confirm,
            )
          : Stack(
              alignment: Alignment.center,
              children: [
                IgnorePointer(
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                Row(
                  children: [
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 2,
                      child: CupertinoPicker.builder(
                        scrollController: _wholeCtrl,
                        itemExtent: 40,
                        useMagnifier: true,
                        magnification: 1.06,
                        squeeze: 1.15,
                        selectionOverlay: const SizedBox.shrink(),
                        childCount: wholeCount,
                        onSelectedItemChanged: (idx) => setState(() => _wholeIdx = idx),
                        itemBuilder: (_, idx) => Center(
                          child: Text(
                            '${widget.minWhole + idx}',
                            style: TextStyle(
                              fontFamily: kAppFontFamily,
                              fontFamilyFallback: kAppFontFallback,
                              fontSize: 21,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '.',
                      style: TextStyle(
                        fontFamily: kAppFontFamily,
                        fontFamilyFallback: kAppFontFallback,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    Expanded(
                      flex: 1,
                      child: CupertinoPicker(
                        scrollController: _decCtrl,
                        itemExtent: 40,
                        useMagnifier: true,
                        magnification: 1.06,
                        squeeze: 1.15,
                        selectionOverlay: const SizedBox.shrink(),
                        onSelectedItemChanged: (idx) => setState(() => _decIdx = idx),
                        children: [
                          for (final d in widget.decimals)
                            Center(
                              child: Text(
                                '$d',
                                style: TextStyle(
                                  fontFamily: kAppFontFamily,
                                  fontFamilyFallback: kAppFontFallback,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w500,
                                  color: palette.ink,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 28),
                      child: Text(
                        widget.unit,
                        style: TextStyle(
                          fontFamily: kAppFontFamily,
                          fontFamilyFallback: kAppFontFallback,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: palette.sub,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _IosWheelKeyboardInput extends StatelessWidget {
  final TextEditingController controller;
  final String unit;
  final bool decimal;
  final VoidCallback onSubmitted;

  const _IosWheelKeyboardInput({
    required this.controller,
    required this.unit,
    required this.decimal,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: true,
                textAlign: TextAlign.right,
                keyboardType: TextInputType.numberWithOptions(decimal: decimal),
                onSubmitted: (_) => onSubmitted(),
                style: TextStyle(
                  fontFamily: kAppFontFamily,
                  fontFamilyFallback: kAppFontFallback,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                  fontFeatures: kTabularFigures,
                ),
                decoration: InputDecoration.collapsed(
                  hintText: '输入数值',
                  hintStyle: TextStyle(fontSize: 18, color: palette.muted),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              unit,
              style: TextStyle(
                fontFamily: kAppFontFamily,
                fontFamilyFallback: kAppFontFallback,
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: palette.sub,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IosWheelContainer extends StatelessWidget {
  final String title;
  final bool keyboardMode;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onConfirm;
  final Widget child;

  const _IosWheelContainer({
    required this.title,
    required this.keyboardMode,
    required this.onToggleKeyboard,
    required this.onConfirm,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: onToggleKeyboard,
              tooltip: keyboardMode ? '切回滚轮' : '切换键盘',
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                backgroundColor: palette.surface,
                foregroundColor: palette.sub,
                minimumSize: const Size(34, 34),
                padding: const EdgeInsets.all(7),
              ),
              icon: Icon(
                keyboardMode ? Icons.tune_rounded : Icons.keyboard_alt_outlined,
                size: 18,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(height: keyboardMode ? 112 : 204, child: child),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.sub,
                  side: BorderSide(color: palette.hairline),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: onConfirm,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.ink,
                  foregroundColor: palette.onInk,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  '确定',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
