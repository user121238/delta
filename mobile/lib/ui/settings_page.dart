import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../models/voice_persona.dart';
import 'saved_meals_page.dart';
import 'search_page.dart';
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
import 'widgets/delta_nav_bar.dart';
import 'widgets/delta_scene_backdrop.dart';
import 'widgets/shared_widgets.dart';
import 'widgets/theme_style_picker.dart';
import 'widgets/voice_picker_sheet.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final void Function(EntryItem entry)? onJumpToEntry;
  final double? latestWeightJin;
  final int refreshSignal;
  final DeltaThemeStyle themeStyle;
  final ValueChanged<DeltaThemeStyle>? onThemeStyleChanged;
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
    this.onJumpToEntry,
    this.latestWeightJin,
    this.refreshSignal = 0,
    this.themeStyle = DeltaThemeStyle.shanlan,
    this.onThemeStyleChanged,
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
  UserProfile _profile = const UserProfile.unconfigured();
  AiConfig _ai = const AiConfig();
  String _lastBackupAt = '';
  int _activeEntryCount = 0;
  List<String> _bodyTagOptions = kBodyStateTags;
  int _calibratedFoodCount = 0;
  int _savedMealCount = 0;
  DeltaThemeStyle _themeStyle = DeltaThemeStyle.shanlan;
  ThemeMode _themeMode = ThemeMode.system;
  double _fontScale = 1.0;
  String _weightUnit = 'jin';
  WeatherSettings _weatherSettings = const WeatherSettings();
  bool _dailyPoemEnabled = true;
  bool _hasPin = false;
  int _trashCount = 0;
  bool _loading = true;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _themeStyle = widget.themeStyle;
    _themeMode = widget.themeMode;
    _fontScale = widget.fontScale;
    _weightUnit = widget.weightUnit;
    _load();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.themeStyle != oldWidget.themeStyle) {
      _themeStyle = widget.themeStyle;
    }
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
    final seq = ++_loadSeq;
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
      widget.db.getThemeStyleSetting(),
    ]);
    if (!mounted || seq != _loadSeq) return;
    final pinHash = results[2] as String?;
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
      _trashCount = results[4] as int;
      _bodyTagOptions = results[5] as List<String>;
      _activeEntryCount = results[6] as int;
      _themeMode = parsedTheme;
      _weatherSettings = results[8] as WeatherSettings;
      _dailyPoemEnabled = results[9] as bool;
      _calibratedFoodCount = results[10] as int;
      _fontScale = results[11] as double;
      _weightUnit = results[12] as String;
      _savedMealCount = results[13] as int;
      _themeStyle = DeltaThemeStyle.parse(results[14] as String);
      _loading = false;
    });
  }

  String _themeModeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
        ThemeMode.system => '跟随系统',
      };

  Future<void> _openThemeStylePicker() async {
    await showThemeStylePickerSheet(
      context,
      currentStyle: _themeStyle,
      currentMode: _themeMode,
      onStyleChanged: (style) async {
        try {
          await widget.db.saveThemeStyleSetting(style.code);
          if (!mounted) return;
          setState(() => _themeStyle = style);
          widget.onThemeStyleChanged?.call(style);
        } catch (e) {
          if (mounted) showAppToast(context, '保存失败: $e', isError: true);
        }
      },
      onModeChanged: (mode) async {
        final settingStr = switch (mode) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
        };
        try {
          await widget.db.saveThemeModeSetting(settingStr);
          if (!mounted) return;
          setState(() => _themeMode = mode);
          widget.onThemeModeChanged?.call(mode);
        } catch (e) {
          if (mounted) showAppToast(context, '保存失败: $e', isError: true);
        }
      },
    );
  }

  Future<void> _openFontScalePicker() async {
    final picked = await showFontScalePickerSheet(
      context,
      currentScale: _fontScale,
    );
    if (picked == null || !mounted || (picked - _fontScale).abs() < 0.005) {
      return;
    }
    try {
      await widget.db.saveFontScaleSetting(picked);
      if (!mounted) return;
      setState(() => _fontScale = picked);
      widget.onFontScaleChanged?.call(picked);
      showAppToast(context, '文字大小已设为「${formatFontScaleLabel(picked)}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  Future<void> _openWeightUnitPicker() async {
    final picked = await showWeightUnitPickerSheet(
      context,
      currentUnit: _weightUnit,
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

  String _formatGoalRowTrailing(UserProfile profile) {
    final hasTarget = profile.targetWeightConfirmed;
    final hasBudget = profile.budgetConfirmed;
    if (hasTarget && hasBudget) {
      return '${formatWeight(profile.targetWeightJin, space: false)} · ${profile.dailyCalorieBudget} kcal';
    }
    if (hasTarget) {
      return formatWeight(profile.targetWeightJin, space: false);
    }
    if (hasBudget) {
      return '${profile.dailyCalorieBudget} kcal';
    }
    return '去确认';
  }

  Widget _buildProfileBanner(DeltaPalette palette, bool isWide) {
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final tokens = DeltaSceneTokens.of(palette);
    final showAvatar = !isChestnut || isWide;
    final targetTitle = _profile.targetWeightConfirmed
        ? '目标 ${formatWeight(_profile.targetWeightJin)}'
        : '目标待确认';
    final gapText = (_profile.targetWeightConfirmed &&
            widget.latestWeightJin != null)
        ? ((widget.latestWeightJin! - _profile.targetWeightJin) <= 0
            ? ' · 已达成'
            : ' · 差 ${formatWeightDeltaNum(widget.latestWeightJin! - _profile.targetWeightJin)} $weightUnitLabel')
        : '';
    final budgetText = _profile.budgetConfirmed
        ? '预算 ${_profile.dailyCalorieBudget} kcal'
        : '预算待确认';
    final scrimColors = palette.isDark
        ? (isChestnut
            ? [const Color(0xA62E2433), const Color(0x332E2433)]
            : [const Color(0xA60E1A38), const Color(0x330E1A38)])
        : (isChestnut
            ? [const Color(0xCCFFF3D1), const Color(0x28FFF3D1)]
            : [const Color(0xDCF1F9FF), const Color(0x36F1F9FF)]);

    return InkWell(
      onTap: () => _pushSubPage(
        PersonalGoalSubPage(
          db: widget.db,
          initialProfile: _profile,
          latestWeightJin: widget.latestWeightJin,
          onSaved: widget.onChanged,
        ),
      ),
      borderRadius: BorderRadius.circular(palette.cardRadius),
      child: Container(
        key: const ValueKey('me-profile-banner'),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        constraints: const BoxConstraints(minHeight: 112),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(palette.cardRadius),
          boxShadow: palette.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: DeltaSceneBackdrop(
                style: palette.style,
                isDark: palette.isDark,
                compact: true,
                banner: true,
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: const [0.0, 0.72],
                    colors: scrimColors,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
              child: Row(
                children: [
                  if (showAvatar) ...[
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: tokens.glassBg,
                        shape: BoxShape.circle,
                        border: Border.all(color: tokens.glassBorder),
                      ),
                      child: Icon(
                        Icons.terrain_rounded,
                        size: 24,
                        color: tokens.heroInk,
                      ),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    flex: isChestnut && !isWide ? 3 : 5,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$targetTitle$gapText',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: tokens.heroInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '已记 $_activeEntryCount 条有效记录 · $budgetText',
                          key: const ValueKey('me-profile-stats'),
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: isChestnut ? tokens.heroInk : tokens.heroSub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isChestnut && !isWide) const Spacer(flex: 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final hasKey = _ai.resolveRoute(false).apiKey.trim().isNotEmpty;
    final aiModelTitle = _ai.model.trim().isEmpty ? '未选择模型' : _ai.model.trim();
    final backupOverdue = shouldWarnBackupOverdue(
      _lastBackupAt,
      _activeEntryCount,
    );

    Widget buildFrequentGroup() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            settingsGroupHeader('常用入口'),
            settingsGroupedContainer(
              children: [
                settingsTileRow(
                  icon: Icons.track_changes_outlined,
                  title: '个人目标与偏好',
                  subtitle: '目标与每日预算',
                  trailingText: _formatGoalRowTrailing(_profile),
                  onTap: () => _pushSubPage(
                    PersonalGoalSubPage(
                      db: widget.db,
                      initialProfile: _profile,
                      latestWeightJin: widget.latestWeightJin,
                      onSaved: widget.onChanged,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.restaurant_menu_rounded,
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
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.bookmark_border_rounded,
                  title: '食物热量校准库',
                  subtitle: '查看与维护个人校准基准',
                  trailingText: '$_calibratedFoodCount 项',
                  onTap: () => _pushSubPage(
                    FoodCalibrationSubPage(
                      db: widget.db,
                      onChanged: widget.onChanged,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.search_rounded,
                  title: '搜索记录',
                  subtitle: '查找饮食、运动、体重与随记',
                  onTap: () => _pushSubPage(
                    SearchPage(
                      db: widget.db,
                      media: widget.media,
                      onDataChanged: () async => widget.onChanged(),
                      onJumpToTimeline: widget.onJumpToEntry,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.monitor_weight_outlined,
                  title: '体重单位',
                  subtitle: '仅改变显示，不改写历史数值',
                  trailingText: _weightUnit == 'kg' ? 'kg' : '斤',
                  onTap: _openWeightUnitPicker,
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.label_outline_rounded,
                  title: '每日状态标签',
                  subtitle: '自定义身体状态记录选项',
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
          ],
        );

    Widget buildAppearanceGroup() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            settingsGroupHeader('外观与偏好'),
            settingsGroupedContainer(
              children: [
                settingsTileRow(
                  icon: Icons.layers_outlined,
                  title: '界面模式',
                  subtitle: widget.uiMode == UiModes.lite
                      ? '轻量版 · 极简记录与陪伴'
                      : '完整版 · 全部工具与明细',
                  trailingText:
                      widget.uiMode == UiModes.lite ? '切完整版' : '切轻量版',
                  trailingColor: palette.accent,
                  onTap: () {
                    final next = widget.uiMode == UiModes.lite
                        ? UiModes.full
                        : UiModes.lite;
                    widget.onUiModeChanged?.call(next);
                  },
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.palette_outlined,
                  title: '外观与主题',
                  subtitle: _themeStyle.tagline,
                  trailingText:
                      '${_themeStyle.label} · ${_themeModeLabel(_themeMode)}',
                  onTap: _openThemeStylePicker,
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.text_fields_rounded,
                  title: '字体大小',
                  subtitle: '调整全局文字显示比例',
                  trailingText: formatFontScaleLabel(_fontScale),
                  onTap: _openFontScalePicker,
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.chat_bubble_outline_rounded,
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
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.wb_sunny_outlined,
                  title: '天气印记',
                  subtitle: '按日记录天气与节气',
                  trailingText:
                      _weatherSettings.enabled && _weatherSettings.hasCity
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
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsSwitchRow(
                  icon: Icons.menu_book_outlined,
                  title: '每日一诗',
                  subtitle: '在首页底部展示一首短诗',
                  value: _dailyPoemEnabled,
                  onChanged: _toggleDailyPoem,
                ),
              ],
            ),
          ],
        );

    Widget buildPrivacyGroup() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            settingsGroupHeader('AI 与隐私'),
            settingsGroupedContainer(
              children: [
                settingsTileRow(
                  icon: Icons.auto_awesome_outlined,
                  title: 'AI 模型设置',
                  subtitle: hasKey ? '已配置服务' : '未配置（离线仍可正常记录）',
                  trailingText: aiModelTitle,
                  onTap: () => _pushSubPage(
                    AiModelSubPage(
                      db: widget.db,
                      initialAi: _ai,
                      onSaved: widget.onChanged,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.lock_outline_rounded,
                  title: '隐私锁与安全',
                  subtitle: '本机 PIN 密码锁与后台自动锁定',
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
          ],
        );

    Widget buildDataGroup() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            settingsGroupHeader('数据与支持'),
            settingsGroupedContainer(
              children: [
                settingsTileRow(
                  icon: Icons.backup_outlined,
                  title: '数据备份与恢复',
                  subtitle: '导出或导入本地记录与图片',
                  trailingText: formatBackupSummary(_lastBackupAt),
                  trailingColor: backupOverdue ? palette.amberAccent : null,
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
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.delete_outline_rounded,
                  title: '回收站',
                  subtitle: '查看并恢复误删记录',
                  trailingText: '$_trashCount 条',
                  isDanger: _trashCount > 0,
                  onTap: () => _pushSubPage(
                    TrashSubPage(
                      db: widget.db,
                      media: widget.media,
                      onDataChanged: widget.onChanged,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 62, color: palette.hairline),
                settingsTileRow(
                  icon: Icons.info_outline_rounded,
                  title: '关于 Delta',
                  subtitle: '版本信息与更新日志',
                  trailingText: 'v$kAppVersion',
                  onTap: () => _pushSubPage(const AboutSubPage()),
                ),
              ],
            ),
          ],
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;
        return ColoredBox(
          color: palette.canvas,
          child: Column(
            children: [
              // Clean header matching prototype "我的"
              Container(
                color: palette.canvas,
                padding: EdgeInsets.fromLTRB(
                  isWide ? 28 : 20,
                  10,
                  isWide ? 24 : 16,
                  8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '我的',
                            style: TextStyle(
                              fontSize: isWide ? 26 : 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: palette.ink,
                            ),
                          ),
                          Text(
                            'Delta · 轻迹',
                            style: TextStyle(fontSize: 12, color: palette.muted),
                          ),
                        ],
                      ),
                    ),
                    if (_hasPin && widget.onLockNow != null) ...[
                      IconButton(
                        onPressed: widget.onLockNow,
                        tooltip: '立即锁定',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: palette.card,
                          side: BorderSide(color: palette.hairline),
                          shape: const CircleBorder(),
                        ),
                        icon: Icon(
                          Icons.lock_outline_rounded,
                          size: 19,
                          color: palette.ink,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    IconButton(
                      onPressed: _openThemeStylePicker,
                      tooltip: '外观与主题',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: palette.card,
                        side: BorderSide(color: palette.hairline),
                        shape: const CircleBorder(),
                      ),
                      icon: Icon(
                        Icons.palette_outlined,
                        size: 19,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: _loading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: palette.accent,
                          strokeWidth: 2,
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.only(top: 4, bottom: 36),
                        children: [
                          Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: isWide ? 960 : double.infinity,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildProfileBanner(palette, isWide),
                                  if (isWide)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 11,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                buildFrequentGroup(),
                                                buildAppearanceGroup(),
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            flex: 10,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                buildPrivacyGroup(),
                                                buildDataGroup(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else ...[
                                    buildFrequentGroup(),
                                    buildAppearanceGroup(),
                                    buildPrivacyGroup(),
                                    buildDataGroup(),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
