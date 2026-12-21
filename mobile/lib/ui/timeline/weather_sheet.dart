import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';

IconData weatherIconFor(String condition, String label) {
  if (label.contains('风')) return Icons.air_rounded;
  if (label.contains('雪')) return Icons.ac_unit_rounded;
  if (label.contains('雨')) return Icons.grain_rounded;
  if (label.contains('阴')) return Icons.cloud_outlined;
  if (label.contains('多云') || label.contains('雾')) return Icons.filter_drama_outlined;
  return switch (condition) {
    WeatherConditions.sunny => Icons.wb_sunny_outlined,
    WeatherConditions.rain => Icons.grain_rounded,
    WeatherConditions.cold => Icons.ac_unit_rounded,
    WeatherConditions.warm => Icons.wb_sunny_rounded,
    _ => Icons.cloud_outlined,
  };
}

class WeatherEditResult {
  final bool cleared;
  final DailyWeather? weather;

  const WeatherEditResult.cleared()
      : cleared = true,
        weather = null;

  const WeatherEditResult.saved(DailyWeather value)
      : cleared = false,
        weather = value;
}

const List<({String label, String condition, int? wmoCode})> _kManualWeatherPresets = [
  (label: '晴', condition: WeatherConditions.sunny, wmoCode: 0),
  (label: '多云', condition: WeatherConditions.cloudy, wmoCode: 2),
  (label: '阴', condition: WeatherConditions.cloudy, wmoCode: 3),
  (label: '雨', condition: WeatherConditions.rain, wmoCode: 61),
  (label: '降温', condition: WeatherConditions.cold, wmoCode: null),
  (label: '微风', condition: WeatherConditions.sunny, wmoCode: 1),
];

Future<WeatherEditResult?> showWeatherEditSheet({
  required BuildContext context,
  required String dateKey,
  required DailyWeather existing,
}) {
  return showModalBottomSheet<WeatherEditResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _WeatherEditSheet(dateKey: dateKey, existing: existing),
  );
}

class _WeatherEditSheet extends StatefulWidget {
  final String dateKey;
  final DailyWeather existing;

  const _WeatherEditSheet({
    required this.dateKey,
    required this.existing,
  });

  @override
  State<_WeatherEditSheet> createState() => _WeatherEditSheetState();
}

class _WeatherEditSheetState extends State<_WeatherEditSheet> {
  late String _label;
  late String _condition;
  int? _wmoCode;
  late final TextEditingController _tempCtrl;

  @override
  void initState() {
    super.initState();
    _label = widget.existing.label.trim().isEmpty ? '多云' : widget.existing.label.trim();
    _condition = widget.existing.condition;
    _wmoCode = widget.existing.wmoCode;
    final initTemp = widget.existing.tempCurrent ??
        widget.existing.tempMax ??
        widget.existing.tempMin;
    _tempCtrl = TextEditingController(
      text: initTemp != null ? initTemp.round().toString() : '',
    );
  }

  @override
  void dispose() {
    _tempCtrl.dispose();
    super.dispose();
  }

  void _bumpTemp(int delta) {
    final cur = int.tryParse(_tempCtrl.text.trim()) ?? 20;
    final next = (cur + delta).clamp(-40, 55);
    _tempCtrl.text = '$next';
    setState(() {});
  }

  void _save() {
    final parsedTemp = double.tryParse(_tempCtrl.text.trim());
    final resolvedCondition = _label == '降温'
        ? WeatherConditions.cold
        : (_label == '雨'
            ? WeatherConditions.rain
            : (parsedTemp != null && parsedTemp <= 13 && _condition != WeatherConditions.rain
                ? WeatherConditions.cold
                : (parsedTemp != null && parsedTemp >= 29 && _condition != WeatherConditions.rain
                    ? WeatherConditions.warm
                    : _condition)));
    Navigator.pop(
      context,
      WeatherEditResult.saved(
        DailyWeather(
          date: widget.dateKey,
          wmoCode: _wmoCode,
          condition: resolvedCondition,
          label: _label,
          tempMin: widget.existing.tempMin,
          tempMax: widget.existing.tempMax,
          tempCurrent: parsedTemp,
          isManual: true,
          updatedAt: DateTime.now().toIso8601String(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 18 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: kHairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  '${widget.dateKey.substring(5)} 天气印记',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: kInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const Spacer(),
                if (widget.existing.isManual)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: kHairline),
                    ),
                    child: Text('已手动微调', style: TextStyle(fontSize: 11, color: kMuted)),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '手动修改后，当日自动刷新不会覆盖此记录',
              style: TextStyle(fontSize: 12, color: kMuted),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in _kManualWeatherPresets)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _label = preset.label;
                        _condition = preset.condition;
                        _wmoCode = preset.wmoCode;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _label == preset.label ? kInk : kSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _label == preset.label ? kInk : kHairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            weatherIconFor(preset.condition, preset.label),
                            size: 14,
                            color: _label == preset.label ? kOnInk : kSub,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            preset.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _label == preset.label
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: _label == preset.label ? kOnInk : kInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('温度 (°C)', style: TextStyle(fontSize: 13, color: kSub)),
                const Spacer(),
                IconButton(
                  onPressed: () => _bumpTemp(-1),
                  icon: Icon(Icons.remove_circle_outline_rounded, size: 22, color: kSub),
                ),
                SizedBox(
                  width: 68,
                  child: TextField(
                    controller: _tempCtrl,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(signed: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,2}')),
                    ],
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                      fontFeatures: kTabularFigures,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                      filled: true,
                      fillColor: kSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: kHairline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: kHairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: kInk),
                      ),
                      hintText: '--',
                      hintStyle: TextStyle(color: kMuted),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _bumpTemp(1),
                  icon: Icon(Icons.add_circle_outline_rounded, size: 22, color: kSub),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context, const WeatherEditResult.cleared()),
                  style: TextButton.styleFrom(foregroundColor: kDanger),
                  child: const Text('清除当日天气', style: TextStyle(fontSize: 13)),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('取消', style: TextStyle(fontSize: 13.5, color: kSub)),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: kInk,
                    foregroundColor: kOnInk,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('保存', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
