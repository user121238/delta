import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import '../../services/weather_service.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

class WeatherSubPage extends StatefulWidget {
  final AppDb db;
  final WeatherSettings initialSettings;
  final VoidCallback onChanged;

  const WeatherSubPage({
    super.key,
    required this.db,
    required this.initialSettings,
    required this.onChanged,
  });

  @override
  State<WeatherSubPage> createState() => _WeatherSubPageState();
}

class _WeatherSubPageState extends State<WeatherSubPage> {
  late WeatherSettings _settings;
  final _searchCtrl = TextEditingController();
  List<WeatherCityOption> _results = const [];
  DailyWeather? _todayWeather;
  bool _searching = false;
  bool _refreshing = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
    _loadTodayWeather();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTodayWeather() async {
    final cur = await widget.db.getDailyWeather(AppDb.todayIso());
    if (mounted) {
      setState(() => _todayWeather = cur);
    }
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value && !_settings.hasCity) {
      showAppToast(context, '请先搜索或选择一个城市');
      return;
    }
    final next = _settings.copyWith(enabled: value);
    await widget.db.saveWeatherSettings(next);
    if (!mounted) return;
    setState(() => _settings = next);
    widget.onChanged();
    if (value) {
      await _refreshNow(silentIfFailed: true);
    }
  }

  Future<void> _selectCity(WeatherCityOption city) async {
    final next = WeatherSettings(
      enabled: true,
      cityName: city.name,
      latitude: city.latitude,
      longitude: city.longitude,
    );
    await widget.db.saveWeatherSettings(next);
    if (!mounted) return;
    setState(() {
      _settings = next;
      _results = const [];
      _searchError = null;
      _searchCtrl.clear();
    });
    widget.onChanged();
    showAppToast(context, '已选定「${city.name}」并开启天气印记');
    await _refreshNow(silentIfFailed: true);
  }

  Future<void> _search() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty || _searching) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final list = await WeatherService.searchCities(query);
      if (!mounted) return;
      setState(() {
        _results = list;
        if (list.isEmpty) _searchError = '未找到匹配城市，请尝试更短的关键词（如「深圳」）';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _searchError = '搜索失败，请检查网络连接');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _refreshNow({bool silentIfFailed = false}) async {
    if (!_settings.hasCity || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      final updated = await WeatherService.maybeRefreshTodayWeather(
        widget.db,
        force: true,
      );
      await _loadTodayWeather();
      widget.onChanged();
      if (!mounted) return;
      if (updated != null) {
        showAppToast(context, '已更新今日天气：${updated.displayText}');
      } else if (!silentIfFailed) {
        showAppToast(context, '暂时无法获取天气，稍后再试', isError: true);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(context, title: '天气印记'),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          settingsGroupHeader('状态'),
          settingsGroupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('启用天气印记', style: TextStyle(fontSize: 15, color: kInk)),
                          const SizedBox(height: 2),
                          Text(
                            _settings.hasCity
                                ? '当前城市：${_settings.cityName}'
                                : '请先在下方选择城市',
                            style: TextStyle(fontSize: 12.5, color: kMuted),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _settings.enabled,
                      activeTrackColor: kInk,
                      onChanged: _toggleEnabled,
                    ),
                  ],
                ),
              ),
              if (_settings.hasCity) ...[
                Divider(height: 1, indent: 20, color: kHairline),
                settingsNavRow(
                  title: '今日天气快照',
                  trailing: _refreshing
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 1.8, color: kSub),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _todayWeather?.displayText ?? '点击拉取',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: _todayWeather != null ? kInk : kCobaltAccent,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.refresh_rounded, size: 17, color: kSub),
                          ],
                        ),
                  onTap: _refreshing ? null : () => _refreshNow(),
                ),
              ],
            ],
          ),

          settingsGroupHeader('搜索城市（免定位权限）'),
          settingsGroupedContainer(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _search(),
                        style: TextStyle(fontSize: 15, color: kInk),
                        decoration: InputDecoration.collapsed(
                          hintText: '输入城市名，如「深圳」「龙岗」',
                          hintStyle: TextStyle(fontSize: 14, color: kMuted),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _searching ? null : _search,
                      style: FilledButton.styleFrom(
                        backgroundColor: kInk,
                        foregroundColor: kOnInk,
                        minimumSize: const Size(58, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      ),
                      child: _searching
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 1.8, color: kOnInk),
                            )
                          : const Text('搜索', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              ),
              if (_searchError != null) ...[
                Divider(height: 1, color: kHairline),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Text(_searchError!, style: TextStyle(fontSize: 12.5, color: kMuted)),
                ),
              ],
              if (_results.isNotEmpty) ...[
                for (final city in _results) ...[
                  Divider(height: 1, indent: 16, color: kHairline),
                  settingsNavRow(
                    title: city.subtitle.isEmpty ? city.name : '${city.name} · ${city.subtitle}',
                    trailing: Text(
                      '${city.latitude.toStringAsFixed(1)}, ${city.longitude.toStringAsFixed(1)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    onTap: () => _selectCity(city),
                  ),
                ],
              ],
            ],
          ),

          settingsGroupHeader('常用城市'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final city in kPresetWeatherCities)
                  GestureDetector(
                    onTap: () => _selectCity(city),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: _settings.cityName == city.name ? kInk : kCanvas,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _settings.cityName == city.name ? kInk : kHairline,
                        ),
                      ),
                      child: Text(
                        city.name,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: _settings.cityName == city.name
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _settings.cityName == city.name ? kOnInk : kInk,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
            child: Text(
              '使用 Open-Meteo 免费天气接口，不申请 GPS 定位权限；每 3 小时最多静默更新一次今日天气，断网时静默跳过。历史天气永久保存在本地并随备份导出。',
              style: TextStyle(fontSize: 12, height: 1.55, color: kMuted),
            ),
          ),
        ],
      ),
    );
  }
}
