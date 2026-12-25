import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../models/voice_persona.dart';
import 'settings/about_page.dart';
import 'settings/ai_model_page.dart';
import 'settings/body_tags_page.dart';
import 'settings/data_backup_page.dart';
import 'settings/food_calibration_page.dart';
import 'settings/personal_goal_page.dart';
import 'settings/security_page.dart';
import 'settings/settings_shared.dart';
import 'settings/trash_page.dart';
import 'settings/weather_page.dart';
import 'saved_meals_page.dart';
import 'widgets/shared_widgets.dart';
import 'widgets/voice_picker_sheet.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final double? latestWeightJin;
  final int refreshSignal;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final double fontScale;
  final ValueChanged<double>? onFontScaleChanged;
  final String weightUnit;
  final ValueChanged<String>? onWeightUnitChanged;
  final String uiMode;
  final ValueChanged<String>? onUiModeChanged;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle>? onVoiceStyleChanged;

  const SettingsPage({
    super.key,
    required this.db,
    required this.media,
    required this.onChanged,
    this.onLockNow,
    this.latestWeightJin,
    this.refreshSignal = 0,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.fontScale = 1.0,
    this.onFontScaleChanged,
    this.weightUnit = 'jin',
    this.onWeightUnitChanged,
    this.uiMode = UiModes.full,
    this.onUiModeChanged,
    this.voiceStyle = VoiceStyle.buddy,
    this.onVoiceStyleChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  UserProfile _profile = const UserProfile();
  AiConfig _ai = const AiConfig();
  String _lastBackupAt = '';
  int _activeEntryCount = 0;
  List<String> _bodyTagOptions = kBodyStateTags;
  int _calibratedFoodCount = 0;
  int _savedMealCount = 0;
  ThemeMode _themeMode = ThemeMode.system;
  double _fontScale = 1.0;
  String _weightUnit = 'jin';
  WeatherSettings _weatherSettings = const WeatherSettings();
  bool _dailyPoemEnabled = true;
  bool _hasPin = false;
  int _trashCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.themeMode;
    _fontScale = widget.fontScale;
    _weightUnit = widget.weightUnit;
    _load();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.themeMode != oldWidget.themeMode) {
      _themeMode = widget.themeMode;
    }
    if ((widget.fontScale - oldWidget.fontScale).abs() > 0.005) {
      _fontScale = widget.fontScale;
    }
    if (widget.weightUnit != oldWidget.weightUnit) {
      _weightUnit = widget.weightUnit;
    }
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      _load();
    }
  }

  Future<void> _load() async {
    final results = await Future.wait([
      widget.db.getProfile(),
      widget.db.getAiConfig(),
      widget.db.getLocalPinHash(),
      widget.db.getLastBackupAt(),
      widget.db.countDeletedEntries(),
      widget.db.getBodyTagOptions(),
      widget.db.countActiveEntries(),
      widget.db.getThemeModeSetting(),
      widget.db.getWeatherSettings(),
      widget.db.getDailyPoemEnabled(),
      widget.db.countCalibratedFoods(),
      widget.db.getFontScaleSetting(),
      widget.db.getWeightUnitSetting(),
      widget.db.countSavedMeals(),
    ]);
    if (!mounted) return;
    final pinHash = results[2] as String?;
    final trashCount = results[4] as int;
    final rawTheme = results[7] as String;
    final parsedTheme = switch (rawTheme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    setState(() {
      _profile = results[0] as UserProfile;
      _ai = results[1] as AiConfig;
      _hasPin = pinHash != null && pinHash.isNotEmpty;
      _lastBackupAt = results[3] as String;
      _trashCount = trashCount;
      _bodyTagOptions = results[5] as List<String>;
      _activeEntryCount = results[6] as int;
      _themeMode = parsedTheme;
      _weatherSettings = results[8] as WeatherSettings;
      _dailyPoemEnabled = results[9] as bool;
      _calibratedFoodCount = results[10] as int;
      _fontScale = results[11] as double;
      _weightUnit = results[12] as String;
      _savedMealCount = results[13] as int;
      _loading = false;
    });
  }

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
        ThemeMode.system => '跟随系统',
      };

  Future<void> _openThemePicker() async {
    final picked = await showDeltaBottomSheet<ThemeMode>(
      context: context,
      isScrollControlled: false,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '外观主题',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: palette.ink),
            ),
            const SizedBox(height: 4),
            Text(
              '可选择固定浅色/深色，或随系统自动切换',
              style: TextStyle(fontSize: 12, color: palette.sub),
            ),
            const SizedBox(height: 10),
            for (final opt in const [
              (ThemeMode.system, '跟随系统', Icons.brightness_auto_outlined),
              (ThemeMode.light, '浅色模式', Icons.light_mode_outlined),
              (ThemeMode.dark, '深色模式', Icons.dark_mode_outlined),
            ])
              InkWell(
                onTap: () => Navigator.pop(ctx, opt.$1),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
                  child: Row(
                    children: [
                      Icon(opt.$3, size: 19, color: palette.ink),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: _themeMode == opt.$1 ? FontWeight.w600 : FontWeight.w400,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (_themeMode == opt.$1)
                        Icon(Icons.check_rounded, size: 19, color: palette.cobaltAccent),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked == null || !mounted || picked == _themeMode) return;
    final settingStr = switch (picked) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    try {
      await widget.db.saveThemeModeSetting(settingStr);
      if (!mounted) return;
      setState(() => _themeMode = picked);
      widget.onThemeModeChanged?.call(picked);
      showAppToast(context, '外观已切换为「${_themeModeLabel(picked)}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  static const List<(double, String)> _fontScalePresets = [
    (0.90, '较小'),
    (1.00, '标准'),
    (1.12, '偏大'),
    (1.25, '大号'),
    (1.38, '超大'),
  ];

  String _fontScaleLabel(double scale) {
    for (final p in _fontScalePresets) {
      if ((scale - p.$1).abs() < 0.03) return p.$2;
    }
    return '${(scale * 100).round()}%';
  }

  Future<void> _openFontScalePicker() async {
    var draft = _fontScale;
    final picked = await showDeltaBottomSheet<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final palette = DeltaPalette.of(sheetCtx);
          final nearestIdx = _fontScalePresets.indexWhere((p) => (draft - p.$1).abs() < 0.03);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '字体大小',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.ink),
                  ),
                  const Spacer(),
                  Text(
                    '${_fontScaleLabel(draft)} · ${(draft * 100).round()}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.amberAccent,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Live preview card scaled only inside the preview box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: MediaQuery(
                  data: MediaQuery.of(sheetCtx).copyWith(
                    textScaler: TextScaler.linear(draft),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '12月22日 · 今天',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '午餐 · 卤鸡腿米饭  520 kcal',
                        style: TextStyle(
                          fontSize: 14,
                          color: palette.sub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '「明月松间照，清泉石上流」· 王维',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: kProseFontFamily,
                            fontFamilyFallback: kProseFontFallback,
                            fontSize: 11.5,
                            color: palette.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SliderTheme(
                data: SliderTheme.of(sheetCtx).copyWith(
                  activeTrackColor: palette.ink,
                  inactiveTrackColor: palette.hairline,
                  thumbColor: palette.amberAccent,
                  overlayColor: palette.amberAccent.withValues(alpha: 0.16),
                ),
                child: Slider(
                  value: draft.clamp(0.90, 1.38),
                  min: 0.90,
                  max: 1.38,
                  divisions: 16,
                  onChanged: (v) => setSheetState(() => draft = double.parse(v.toStringAsFixed(2))),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < _fontScalePresets.length; i++)
                    GestureDetector(
                      onTap: () => setSheetState(() => draft = _fontScalePresets[i].$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: nearestIdx == i ? palette.ink : palette.surface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _fontScalePresets[i].$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: nearestIdx == i ? FontWeight.w600 : FontWeight.w400,
                            color: nearestIdx == i ? palette.onInk : palette.sub,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.sub,
                        side: BorderSide(color: palette.hairline),
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, draft),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.ink,
                        foregroundColor: palette.onInk,
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('应用', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (picked == null || !mounted || (picked - _fontScale).abs() < 0.005) return;
    try {
      await widget.db.saveFontScaleSetting(picked);
      if (!mounted) return;
      setState(() => _fontScale = picked);
      widget.onFontScaleChanged?.call(picked);
      showAppToast(context, '文字大小已设为「${_fontScaleLabel(picked)}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  Future<void> _openWeightUnitPicker() async {
    final picked = await showDeltaBottomSheet<String>(
      context: context,
      isScrollControlled: false,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '体重单位',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: palette.ink),
            ),
            const SizedBox(height: 4),
            Text(
              '仅影响显示与输入，历史记录会自动换算',
              style: TextStyle(fontSize: 12, color: palette.sub),
            ),
            const SizedBox(height: 10),
            for (final opt in const [
              ('jin', '斤'),
              ('kg', '公斤 (kg)'),
            ])
              InkWell(
                onTap: () => Navigator.pop(ctx, opt.$1),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: _weightUnit == opt.$1 ? FontWeight.w600 : FontWeight.w400,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (_weightUnit == opt.$1)
                        Icon(Icons.check_rounded, size: 19, color: palette.cobaltAccent),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    if (picked == null || !mounted || picked == _weightUnit) return;
    try {
      await widget.db.saveWeightUnitSetting(picked);
      if (!mounted) return;
      setDeltaWeightUnit(picked);
      setState(() => _weightUnit = picked);
      widget.onWeightUnitChanged?.call(picked);
      widget.onChanged();
      showAppToast(context, '体重单位已切换为「${picked == 'kg' ? 'kg' : '斤'}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  Future<void> _toggleDailyPoem(bool value) async {
    try {
      await widget.db.saveDailyPoemEnabled(value);
      if (!mounted) return;
      setState(() => _dailyPoemEnabled = value);
      widget.onChanged();
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  Future<void> _pushSubPage(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => page),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = _ai.resolveRoute(false).apiKey.trim().isNotEmpty;
    final aiModelTitle = _ai.model.trim().isEmpty ? '未选择模型' : _ai.model.trim();

    return Container(
      color: kBackdrop,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
            decoration: BoxDecoration(
              color: kCanvas,
              border: Border(bottom: BorderSide(color: kHairline)),
            ),
            child: Row(
              children: [
                Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: kInk,
                  ),
                ),
                const Spacer(),
                if (_hasPin && widget.onLockNow != null)
                  IconButton(
                    onPressed: widget.onLockNow,
                    tooltip: '立即锁定',
                    icon: Icon(Icons.lock_outline_rounded, size: 20, color: kSub),
                  ),
              ],
            ),
          ),

          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
                : ListView(
                    padding: const EdgeInsets.only(top: 4, bottom: 36),
                    children: [
                      settingsGroupHeader('界面与语气'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.layers_outlined,
                            iconBg: kAmberAccent,
                            title: '界面模式',
                            subtitle: widget.uiMode == UiModes.lite
                                ? '轻量版 · 极简记录与陪伴'
                                : '完整版 · 全部工具与明细（可一键切轻量版）',
                            trailingText: widget.uiMode == UiModes.lite ? '切完整版' : '切轻量版',
                            trailingColor: kAmberAccent,
                            onTap: () {
                              final next = widget.uiMode == UiModes.lite
                                  ? UiModes.full
                                  : UiModes.lite;
                              widget.onUiModeChanged?.call(next);
                            },
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.chat_bubble_outline_rounded,
                            iconBg: kCobaltAccent,
                            title: '说话风格',
                            subtitle: widget.voiceStyle.tagline,
                            trailingText: widget.voiceStyle.label,
                            onTap: () async {
                              final picked = await showVoiceStylePickerSheet(
                                context,
                                current: widget.voiceStyle,
                              );
                              if (picked != null && picked != widget.voiceStyle) {
                                widget.onVoiceStyleChanged?.call(picked);
                              }
                            },
                          ),
                        ],
                      ),

                      settingsGroupHeader('个人与记录'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.track_changes_outlined,
                            iconBg: kCobaltAccent,
                            title: '个人目标与偏好',
                            subtitle: '目标体重、代谢与每日预算',
                            trailingText: _profile.budgetConfirmed
                                ? '${formatWeight(_profile.targetWeightJin, space: false)} · ${_profile.dailyCalorieBudget} kcal'
                                : '预算待确认',
                            onTap: () => _pushSubPage(
                              PersonalGoalSubPage(
                                db: widget.db,
                                initialProfile: _profile,
                                latestWeightJin: widget.latestWeightJin,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.monitor_weight_outlined,
                            iconBg: kIndigoAccent,
                            title: '体重单位',
                            subtitle: '在斤与公斤之间切换',
                            trailingText: _weightUnit == 'kg' ? 'kg' : '斤',
                            onTap: _openWeightUnitPicker,
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.restaurant_menu_rounded,
                            iconBg: kAmberAccent,
                            title: '常用餐',
                            subtitle: '管理固定套餐、份量与推荐时段',
                            trailingText: '$_savedMealCount 份',
                            onTap: () => _pushSubPage(
                              SavedMealsManagePage(
                                db: widget.db,
                                onChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.bookmark_border_rounded,
                            iconBg: kEmeraldAccent,
                            title: '食物热量校准库',
                            subtitle: '常用食物热量基准',
                            trailingText: '$_calibratedFoodCount 项',
                            onTap: () => _pushSubPage(
                              FoodCalibrationSubPage(
                                db: widget.db,
                                onChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.label_outline_rounded,
                            iconBg: kAmberAccent,
                            title: '每日状态标签',
                            subtitle: '自定义标签',
                            trailingText: '${_bodyTagOptions.length} 个',
                            onTap: () => _pushSubPage(
                              BodyTagsSubPage(
                                db: widget.db,
                                initialOptions: _bodyTagOptions,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      settingsGroupHeader('显示与氛围'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.brightness_6_outlined,
                            iconBg: kIndigoAccent,
                            title: '外观主题',
                            subtitle: '浅色、深色或跟随系统',
                            trailingText: _themeModeLabel(_themeMode),
                            onTap: _openThemePicker,
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.text_fields_rounded,
                            iconBg: kCobaltAccent,
                            title: '字体大小',
                            subtitle: '调整全局文字大小',
                            trailingText: _fontScaleLabel(_fontScale),
                            onTap: _openFontScalePicker,
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.wb_sunny_outlined,
                            iconBg: kAmberAccent,
                            title: '天气印记',
                            subtitle: '按日记录天气',
                            trailingText: _weatherSettings.enabled && _weatherSettings.hasCity
                                ? _weatherSettings.cityName
                                : '未开启',
                            onTap: () => _pushSubPage(
                              WeatherSubPage(
                                db: widget.db,
                                initialSettings: _weatherSettings,
                                onChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _switchRow(
                            icon: Icons.menu_book_outlined,
                            iconBg: kEmeraldAccent,
                            title: '每日一诗',
                            subtitle: '时间线底部展示',
                            value: _dailyPoemEnabled,
                            onChanged: _toggleDailyPoem,
                          ),
                        ],
                      ),

                      settingsGroupHeader('AI 与数据'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.auto_awesome_outlined,
                            iconBg: kIndigoAccent,
                            title: 'AI 模型设置',
                            subtitle: hasKey ? '已就绪' : '未配置',
                            trailingText: aiModelTitle,
                            onTap: () => _pushSubPage(
                              AiModelSubPage(
                                db: widget.db,
                                initialAi: _ai,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.backup_outlined,
                            iconBg: kEmeraldAccent,
                            title: '数据备份与恢复',
                            subtitle: '导入与导出备份',
                            trailingText: formatBackupSummary(_lastBackupAt),
                            trailingColor: shouldWarnBackupOverdue(
                              _lastBackupAt,
                              _activeEntryCount,
                            )
                                ? kAmberAccent
                                : null,
                            onTap: () => _pushSubPage(
                              DataBackupSubPage(
                                db: widget.db,
                                media: widget.media,
                                initialLastBackupAt: _lastBackupAt,
                                activeEntryCount: _activeEntryCount,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.delete_outline_rounded,
                            iconBg: kSub,
                            title: '回收站',
                            subtitle: '可恢复误删记录',
                            trailingText: '$_trashCount 条',
                            onTap: () => _pushSubPage(
                              TrashSubPage(
                                db: widget.db,
                                media: widget.media,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.lock_outline_rounded,
                            iconBg: kInk,
                            title: '隐私锁与安全',
                            subtitle: '密码锁与自动锁定',
                            trailingText: _hasPin ? '已开启' : '未开启',
                            onTap: () => _pushSubPage(
                              SecuritySubPage(
                                db: widget.db,
                                initialHasPin: _hasPin,
                                onPinChanged: widget.onChanged,
                                onLockNow: widget.onLockNow,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.info_outline_rounded,
                            iconBg: kSub,
                            title: '关于 Delta',
                            subtitle: '版本与更新日志',
                            trailingText: 'v$kAppVersion',
                            onTap: () => _pushSubPage(const AboutSubPage()),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
      child: Row(
        children: [
          settingsIosIconTile(icon, iconBg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: kInk,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: kMuted),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: kInk,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _categoryRow({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    String? trailingText,
    Color? trailingColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10.5, 12, 10.5),
        child: Row(
          children: [
            settingsIosIconTile(icon, iconBg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: kMuted),
                  ),
                ],
              ),
            ),
            if (trailingText != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 142),
                child: Text(
                  trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: trailingColor ?? kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 19, color: kMuted),
          ],
        ),
      ),
    );
  }
}
