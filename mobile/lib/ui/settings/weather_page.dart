import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../data/china_regions.dart';
import '../../models/delta_models.dart';
import '../../services/weather_service.dart';
import '../widgets/network_consent.dart';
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
    // Warm up offline region cache in background.
    ChinaRegions.load();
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
      showAppToast(context, '请先选择省市区或搜索城市');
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

  Future<void> _openRegionPicker() async {
    final provinces = await ChinaRegions.load();
    if (!mounted || provinces.isEmpty) {
      if (mounted) showAppToast(context, '地区数据加载失败', isError: true);
      return;
    }
    final picked = await _showChinaRegionPickerSheet(
      context,
      provinces: provinces,
      currentCityName: _settings.cityName,
    );
    if (picked != null && mounted) {
      await _selectCity(picked);
    }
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
      // 1. Instant 100% offline China province/city/district lookup.
      final localList = await ChinaRegions.search(query);
      if (localList.isNotEmpty) {
        if (!mounted) return;
        setState(() => _results = localList);
        return;
      }
      // 2. Fallback to online search for overseas cities (consent required).
      if (!mounted) return;
      final consentOk = await ensureNetworkConsent(
        context,
        db: widget.db,
        scope: NetworkConsentScopes.weatherSearch,
        recipient: 'nominatim.openstreetmap.org / geocoding-api.open-meteo.com',
        dataCategories: '你输入的城市搜索词',
      );
      if (!consentOk || !mounted) {
        setState(() => _searchError = '已取消在线搜索，可使用「省 / 市 / 区选择」');
        return;
      }
      final remoteList = await WeatherService.searchCities(query);
      if (!mounted) return;
      setState(() {
        _results = remoteList;
        if (remoteList.isEmpty) {
          _searchError = '未找到匹配地点，可直接使用上方「省 / 市 / 区选择」';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _searchError = '未找到本地匹配且在线搜索失败，可使用「省 / 市 / 区选择」');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _refreshNow({bool silentIfFailed = false}) async {
    if (!_settings.hasCity || _refreshing) return;
    final consentOk = await ensureNetworkConsent(
      context,
      db: widget.db,
      scope: NetworkConsentScopes.weatherForecast,
      recipient: 'api.open-meteo.com',
      dataCategories: '所选城市「${_settings.cityName}」的经纬度坐标',
    );
    if (!consentOk || !mounted) return;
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
    final palette = DeltaPalette.of(context);
    return Scaffold(
      backgroundColor: palette.backdrop,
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
                          Text('启用天气印记', style: TextStyle(fontSize: 15, color: palette.ink)),
                          const SizedBox(height: 2),
                          Text(
                            _settings.hasCity
                                ? '当前位置：${_settings.cityName}'
                                : '请先在下方选择地区',
                            style: TextStyle(fontSize: 12.5, color: palette.muted),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _settings.enabled,
                      activeTrackColor: palette.ink,
                      onChanged: _toggleEnabled,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, indent: 20, color: palette.hairline),
              settingsNavRow(
                title: '省 / 市 / 区选择',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _settings.hasCity ? _settings.cityName : '去选择',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: _settings.hasCity ? palette.sub : palette.cobaltAccent,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: palette.muted),
                  ],
                ),
                onTap: _openRegionPicker,
              ),
              if (_settings.hasCity) ...[
                Divider(height: 1, indent: 20, color: palette.hairline),
                settingsNavRow(
                  title: '今日天气',
                  trailing: _refreshing
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 1.8, color: palette.sub),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _todayWeather?.displayText ?? '点击拉取',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: _todayWeather != null ? palette.ink : palette.cobaltAccent,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.refresh_rounded, size: 17, color: palette.sub),
                          ],
                        ),
                  onTap: _refreshing ? null : () => _refreshNow(),
                ),
              ],
            ],
          ),

          settingsGroupHeader('搜索城市或区县'),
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
                        style: TextStyle(fontSize: 15, color: palette.ink),
                        decoration: InputDecoration.collapsed(
                          hintText: '如「白云」「广州白云区」「龙岗」',
                          hintStyle: TextStyle(fontSize: 14, color: palette.muted),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _searching ? null : _search,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.ink,
                        foregroundColor: palette.onInk,
                        minimumSize: const Size(58, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      ),
                      child: _searching
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 1.8, color: palette.onInk),
                            )
                          : const Text('搜索', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              ),
              if (_searchError != null) ...[
                Divider(height: 1, color: palette.hairline),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Text(_searchError!, style: TextStyle(fontSize: 12.5, color: palette.muted)),
                ),
              ],
              if (_results.isNotEmpty) ...[
                for (final city in _results) ...[
                  Divider(height: 1, indent: 16, color: palette.hairline),
                  settingsNavRow(
                    title: city.subtitle.isEmpty ? city.name : '${city.name} · ${city.subtitle}',
                    trailing: Icon(Icons.chevron_right_rounded, size: 17, color: palette.muted),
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
                        color: _settings.cityName == city.name ? palette.ink : palette.canvas,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _settings.cityName == city.name ? palette.ink : palette.hairline,
                        ),
                      ),
                      child: Text(
                        city.name,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: _settings.cityName == city.name
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _settings.cityName == city.name ? palette.onInk : palette.ink,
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
              '内置全国省市区离线坐标，免 GPS 定位权限；每 3 小时最多静默更新一次今日天气，海外城市自动在线检索。',
              style: TextStyle(fontSize: 12, height: 1.55, color: palette.muted),
            ),
          ),
        ],
      ),
    );
  }
}

Future<WeatherCityOption?> _showChinaRegionPickerSheet(
  BuildContext context, {
  required List<ChinaProvince> provinces,
  required String currentCityName,
}) {
  return showDeltaBottomSheet<WeatherCityOption>(
    context: context,
    builder: (_) => _ChinaRegionPickerBody(
      provinces: provinces,
      currentCityName: currentCityName,
    ),
  );
}

class _ChinaRegionPickerBody extends StatefulWidget {
  final List<ChinaProvince> provinces;
  final String currentCityName;

  const _ChinaRegionPickerBody({
    required this.provinces,
    required this.currentCityName,
  });

  @override
  State<_ChinaRegionPickerBody> createState() => _ChinaRegionPickerBodyState();
}

class _ChinaRegionPickerBodyState extends State<_ChinaRegionPickerBody> {
  late int _provIdx;
  late int _cityIdx;
  late int _distIdx;
  late final FixedExtentScrollController _provCtrl;
  late final FixedExtentScrollController _cityCtrl;
  late final FixedExtentScrollController _distCtrl;

  @override
  void initState() {
    super.initState();
    _provIdx = 0;
    _cityIdx = 0;
    _distIdx = 0;
    final target = widget.currentCityName.trim();
    if (target.isNotEmpty) {
      outer:
      for (var pi = 0; pi < widget.provinces.length; pi++) {
        final p = widget.provinces[pi];
        for (var ci = 0; ci < p.cities.length; ci++) {
          final c = p.cities[ci];
          for (var di = 0; di < c.districts.length; di++) {
            final d = c.districts[di];
            if (d.name == target ||
                c.name == target ||
                c.name.replaceFirst(RegExp(r'市$'), '') == target) {
              _provIdx = pi;
              _cityIdx = ci;
              _distIdx = di;
              break outer;
            }
          }
        }
      }
    }
    _provCtrl = FixedExtentScrollController(initialItem: _provIdx);
    _cityCtrl = FixedExtentScrollController(initialItem: _cityIdx);
    _distCtrl = FixedExtentScrollController(initialItem: _distIdx);
  }

  @override
  void dispose() {
    _provCtrl.dispose();
    _cityCtrl.dispose();
    _distCtrl.dispose();
    super.dispose();
  }

  void _onProvinceChanged(int idx) {
    setState(() {
      _provIdx = idx;
      _cityIdx = 0;
      _distIdx = 0;
    });
    if (_cityCtrl.hasClients) _cityCtrl.jumpToItem(0);
    if (_distCtrl.hasClients) _distCtrl.jumpToItem(0);
  }

  void _onCityChanged(int idx) {
    setState(() {
      _cityIdx = idx;
      _distIdx = 0;
    });
    if (_distCtrl.hasClients) _distCtrl.jumpToItem(0);
  }

  void _confirm() {
    final p = widget.provinces[_provIdx];
    final c = p.cities[_cityIdx];
    final d = c.districts[_distIdx];
    Navigator.of(context).pop(
      WeatherCityOption(
        name: ChinaRegions.formatCityDisplayName(
          province: p.name,
          city: c.name,
          district: d.name,
        ),
        subtitle: ChinaRegions.formatSubtitle(
          province: p.name,
          city: c.name,
          district: d.name,
        ),
        latitude: d.latitude,
        longitude: d.longitude,
      ),
    );
  }

  Widget _wheelItem(String label, Color color) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: kProseFontFamily,
            fontFamilyFallback: kProseFontFallback,
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final cities = widget.provinces[_provIdx].cities;
    final safeCityIdx = _cityIdx.clamp(0, cities.length - 1);
    final districts = cities[safeCityIdx].districts;
    final safeDistIdx = _distIdx.clamp(0, districts.length - 1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '选择省 / 市 / 区',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: palette.ink,
              ),
            ),
            const Spacer(),
            Text(
              districts[safeDistIdx].name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.amberAccent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 210,
          child: Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: CupertinoPicker(
                      scrollController: _provCtrl,
                      itemExtent: 38,
                      useMagnifier: true,
                      magnification: 1.04,
                      squeeze: 1.15,
                      selectionOverlay: const SizedBox.shrink(),
                      onSelectedItemChanged: _onProvinceChanged,
                      children: [
                        for (final p in widget.provinces) _wheelItem(p.name, palette.ink),
                      ],
                    ),
                  ),
                  Expanded(
                    child: CupertinoPicker(
                      scrollController: _cityCtrl,
                      itemExtent: 38,
                      useMagnifier: true,
                      magnification: 1.04,
                      squeeze: 1.15,
                      selectionOverlay: const SizedBox.shrink(),
                      onSelectedItemChanged: _onCityChanged,
                      children: [
                        for (final c in cities) _wheelItem(c.name, palette.ink),
                      ],
                    ),
                  ),
                  Expanded(
                    child: CupertinoPicker(
                      scrollController: _distCtrl,
                      itemExtent: 38,
                      useMagnifier: true,
                      magnification: 1.04,
                      squeeze: 1.15,
                      selectionOverlay: const SizedBox.shrink(),
                      onSelectedItemChanged: (idx) => setState(() => _distIdx = idx),
                      children: [
                        for (final d in districts) _wheelItem(d.name, palette.ink),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
                onPressed: _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: palette.ink,
                  foregroundColor: palette.onInk,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('确定', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
