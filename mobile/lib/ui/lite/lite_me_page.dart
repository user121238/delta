import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../saved_meals_page.dart';
import '../search_page.dart';
import '../settings/about_page.dart';
import '../settings/ai_model_page.dart';
import '../settings/body_tags_page.dart';
import '../settings/data_backup_page.dart';
import '../settings/food_calibration_page.dart';
import '../settings/food_catalog_page.dart';
import '../settings/personal_goal_page.dart';
import '../settings/security_page.dart';
import '../settings/settings_shared.dart';
import '../settings/trash_page.dart';
import '../settings/weather_page.dart';
import '../widgets/delta_nav_bar.dart';
import '../widgets/delta_scene_backdrop.dart';
import '../widgets/shared_widgets.dart';
import '../widgets/theme_style_picker.dart';
import '../widgets/voice_picker_sheet.dart';

class LiteMePage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final UserProfile profile;
  final double? latestWeightJin;
  final List<String> bodyTagOptions;
  final WeatherSettings weatherSettings;
  final DeltaThemeStyle themeStyle;
  final ValueChanged<DeltaThemeStyle>? onThemeStyleChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final double fontScale;
  final ValueChanged<double>? onFontScaleChanged;
  final String weightUnit;
  final ValueChanged<String>? onWeightUnitChanged;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onSwitchToFull;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final void Function(EntryItem entry)? onJumpToEntry;
  final int refreshSignal;

  const LiteMePage({
    super.key,
    required this.db,
    required this.media,
    required this.profile,
    required this.latestWeightJin,
    required this.bodyTagOptions,
    required this.weatherSettings,
    this.themeStyle = DeltaThemeStyle.shanlan,
    this.onThemeStyleChanged,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.fontScale = 1.0,
    this.onFontScaleChanged,
    this.weightUnit = 'jin',
    this.onWeightUnitChanged,
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onSwitchToFull,
    required this.onChanged,
    this.onLockNow,
    this.onJumpToEntry,
    this.refreshSignal = 0,
  });

  @override
  State<LiteMePage> createState() => _LiteMePageState();
}

class _LiteMePageState extends State<LiteMePage> {
  UserProfile _profile = const UserProfile.unconfigured();
  int _calCount = 0;
  int _savedMealCount = 0;
  int _trashCount = 0;
  String _lastBackup = '';
  int _activeEntries = 0;
  bool _hasPin = false;
  AiConfig _ai = const AiConfig();
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile;
    _loadMeta();
  }

  @override
  void didUpdateWidget(covariant LiteMePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profile != oldWidget.profile) {
      _profile = widget.profile;
    }
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      _loadMeta();
    }
  }

  Future<void> _loadMeta() async {
    final seq = ++_loadSeq;
    final results = await Future.wait([
      widget.db.countCalibratedFoods(),
      widget.db.getLastBackupAt(),
      widget.db.countActiveEntries(),
      widget.db.getLocalPinHash(),
      widget.db.getAiConfig(),
      widget.db.countSavedMeals(),
      widget.db.countDeletedEntries(),
      widget.db.getProfile(),
    ]);
    if (!mounted || seq != _loadSeq) return;
    final pin = results[3] as String?;
    setState(() {
      _calCount = results[0] as int;
      _lastBackup = results[1] as String;
      _activeEntries = results[2] as int;
      _hasPin = pin != null && pin.isNotEmpty;
      _ai = results[4] as AiConfig;
      _savedMealCount = results[5] as int;
      _trashCount = results[6] as int;
      _profile = results[7] as UserProfile;
    });
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
    await _loadMeta();
    widget.onChanged();
  }

  Future<void> _pickVoice() async {
    final picked = await showVoiceStylePickerSheet(
      context,
      current: widget.voiceStyle,
    );
    if (picked != null && picked != widget.voiceStyle) {
      widget.onVoiceStyleChanged(picked);
    }
  }

  Future<void> _openAppearanceSheet() async {
    await showThemeStylePickerSheet(
      context,
      currentStyle: widget.themeStyle,
      currentMode: widget.themeMode,
      onStyleChanged: (style) async {
        try {
          await widget.db.saveThemeStyleSetting(style.code);
          if (!mounted) return;
          widget.onThemeStyleChanged?.call(style);
        } catch (e) {
          if (mounted) showAppToast(context, '保存失败: $e', isError: true);
        }
      },
      onModeChanged: (mode) async {
        final raw = switch (mode) {
          ThemeMode.light => 'light',
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
        };
        try {
          await widget.db.saveThemeModeSetting(raw);
          if (!mounted) return;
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
      currentScale: widget.fontScale,
    );
    if (picked == null || !mounted || (picked - widget.fontScale).abs() < 0.005) {
      return;
    }
    try {
      await widget.db.saveFontScaleSetting(picked);
      if (!mounted) return;
      widget.onFontScaleChanged?.call(picked);
      showAppToast(context, '文字大小已设为「${formatFontScaleLabel(picked)}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  Future<void> _openWeightUnitPicker() async {
    final picked = await showWeightUnitPickerSheet(
      context,
      currentUnit: widget.weightUnit,
    );
    if (picked == null || !mounted || picked == widget.weightUnit) return;
    try {
      await widget.db.saveWeightUnitSetting(picked);
      if (!mounted) return;
      setDeltaWeightUnit(picked);
      widget.onWeightUnitChanged?.call(picked);
      widget.onChanged();
      showAppToast(context, '体重单位已切换为「${picked == 'kg' ? 'kg' : '斤'}」');
    } catch (e) {
      if (mounted) showAppToast(context, '保存失败: $e', isError: true);
    }
  }

  String _themeModeText(ThemeMode mode) => switch (mode) {
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
        ThemeMode.system => '跟随系统',
      };

  Future<void> _openToolsSheet() async {
    final action = await showDeltaBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        Widget item(String id, IconData icon, String label, [String? trailing]) =>
            InkWell(
              onTap: () => Navigator.pop(ctx, id),
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: Row(
                    children: [
                      settingsIosIconTile(icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(fontSize: 15, color: palette.ink),
                        ),
                      ),
                      if (trailing != null) ...[
                        Text(
                          trailing,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.muted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: palette.muted,
                      ),
                    ],
                  ),
                ),
              ),
            );

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '全部工具与设置',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 10),
              item('catalog', Icons.menu_book_outlined, '离线食物热量参考表'),
              item('search', Icons.search_rounded, '搜索历史记录'),
              item(
                'tags',
                Icons.label_outline_rounded,
                '每日状态标签',
                '${widget.bodyTagOptions.length} 个',
              ),
              item(
                'ai',
                Icons.auto_awesome_outlined,
                'AI 模型设置',
                _ai.resolveRoute(false).apiKey.trim().isNotEmpty ? '已配置' : '未配置',
              ),
              item(
                'weather',
                Icons.wb_sunny_outlined,
                '天气城市与节气',
                widget.weatherSettings.enabled && widget.weatherSettings.hasCity
                    ? widget.weatherSettings.cityName
                    : '未开启',
              ),
              item(
                'security',
                Icons.lock_outline_rounded,
                '隐私锁与安全',
                _hasPin ? '已开启' : '未开启',
              ),
              item(
                'trash',
                Icons.delete_outline_rounded,
                '回收站',
                '$_trashCount 条',
              ),
              item('about', Icons.info_outline_rounded, '关于 Delta', 'v$kAppVersion'),
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'catalog':
        await _push(
          FoodCatalogSubPage(db: widget.db, onCalibrated: widget.onChanged),
        );
      case 'search':
        await _push(
          SearchPage(
            db: widget.db,
            media: widget.media,
            onDataChanged: () async => widget.onChanged(),
            onJumpToTimeline: widget.onJumpToEntry,
          ),
        );
      case 'tags':
        await _push(
          BodyTagsSubPage(
            db: widget.db,
            initialOptions: widget.bodyTagOptions,
            onSaved: widget.onChanged,
          ),
        );
      case 'ai':
        await _push(
          AiModelSubPage(db: widget.db, initialAi: _ai, onSaved: widget.onChanged),
        );
      case 'weather':
        await _push(
          WeatherSubPage(
            db: widget.db,
            initialSettings: widget.weatherSettings,
            onChanged: widget.onChanged,
          ),
        );
      case 'security':
        await _push(
          SecuritySubPage(
            db: widget.db,
            initialHasPin: _hasPin,
            onPinChanged: widget.onChanged,
            onLockNow: widget.onLockNow,
          ),
        );
      case 'trash':
        await _push(
          TrashSubPage(
            db: widget.db,
            media: widget.media,
            onDataChanged: () async => widget.onChanged(),
          ),
        );
      case 'about':
        await _push(const AboutSubPage());
    }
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
      onTap: () => _push(
        PersonalGoalSubPage(
          db: widget.db,
          initialProfile: _profile,
          latestWeightJin: widget.latestWeightJin,
          onSaved: widget.onChanged,
        ),
      ),
      borderRadius: BorderRadius.circular(palette.cardRadius),
      child: Container(
        key: const ValueKey('lite-me-profile-banner'),
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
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
                          '已记 $_activeEntries 条有效记录 · $budgetText',
                          key: const ValueKey('lite-me-profile-stats'),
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
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: tokens.glassBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: tokens.glassBorder),
                    ),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: tokens.heroInk,
                    ),
                  ),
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
    final backupOverdue = shouldWarnBackupOverdue(_lastBackup, _activeEntries);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;

        return ColoredBox(
          color: palette.canvas,
          child: Column(
            children: [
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
                            '轻量版 · 极简记录',
                            style: TextStyle(fontSize: 12, color: palette.muted),
                          ),
                        ],
                      ),
                    ),
                    if (_hasPin && widget.onLockNow != null)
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
                  ],
                ),
              ),

              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 4, bottom: 36),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? 760 : double.infinity,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildProfileBanner(palette, isWide),

                            // Compact mode switch card
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 16),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.card,
                                borderRadius:
                                    BorderRadius.circular(palette.cardRadius),
                                border: palette.cardBorder,
                                boxShadow: palette.cardShadow,
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 320),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '当前：轻量版',
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '切换完整版不改动任何本机数据',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: palette.sub,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  FilledButton(
                                    onPressed: widget.onSwitchToFull,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: palette.primaryCtaBg,
                                      foregroundColor: palette.onMainButton,
                                      minimumSize: const Size(88, 44),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child: const Text(
                                      '切完整版',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            settingsGroupHeader('常用入口'),
                            settingsGroupedContainer(
                              children: [
                                settingsTileRow(
                                  icon: Icons.track_changes_outlined,
                                  title: '个人目标与预算',
                                  subtitle: (!_profile.targetWeightConfirmed && !_profile.budgetConfirmed)
                                      ? '目标体重与预算待设置'
                                      : !_profile.targetWeightConfirmed
                                          ? '目标体重未设置'
                                          : _profile.budgetConfirmed
                                              ? '${_profile.dailyCalorieBudget} kcal · 运动 ${(_profile.exerciseBonusRatio * 100).round()}%'
                                              : '预算待确认',
                                  trailingText: (_profile.budgetConfirmed &&
                                          _profile.targetWeightConfirmed)
                                      ? '调整'
                                      : '去设置',
                                  onTap: () => _push(
                                    PersonalGoalSubPage(
                                      db: widget.db,
                                      initialProfile: _profile,
                                      latestWeightJin: widget.latestWeightJin,
                                      onSaved: widget.onChanged,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.restaurant_menu_rounded,
                                  title: '常用餐',
                                  subtitle: '常吃的固定搭配',
                                  trailingText: '$_savedMealCount 份',
                                  onTap: () => _push(
                                    SavedMealsManagePage(
                                      db: widget.db,
                                      onChanged: widget.onChanged,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.bookmark_border_rounded,
                                  title: '我记住的常吃菜',
                                  subtitle: '已维护的个人食物校准',
                                  trailingText: '$_calCount 项',
                                  onTap: () => _push(
                                    FoodCalibrationSubPage(
                                      db: widget.db,
                                      onChanged: widget.onChanged,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.search_rounded,
                                  title: '搜索记录',
                                  subtitle: '查找饮食、运动、体重与随记',
                                  onTap: () => _push(
                                    SearchPage(
                                      db: widget.db,
                                      media: widget.media,
                                      onDataChanged: () async => widget.onChanged(),
                                      onJumpToTimeline: widget.onJumpToEntry,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.monitor_weight_outlined,
                                  title: '体重单位',
                                  subtitle: '仅改变显示，不改写历史数值',
                                  trailingText:
                                      widget.weightUnit == 'kg' ? 'kg' : '斤',
                                  onTap: _openWeightUnitPicker,
                                ),
                              ],
                            ),

                            settingsGroupHeader('外观与偏好'),
                            settingsGroupedContainer(
                              children: [
                                settingsTileRow(
                                  icon: Icons.palette_outlined,
                                  title: '外观与主题',
                                  subtitle: widget.themeStyle.tagline,
                                  trailingText:
                                      '${widget.themeStyle.label} · ${_themeModeText(widget.themeMode)}',
                                  onTap: _openAppearanceSheet,
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.chat_bubble_outline_rounded,
                                  title: '说话风格',
                                  subtitle: widget.voiceStyle.tagline,
                                  trailingText: widget.voiceStyle.label,
                                  onTap: _pickVoice,
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.text_fields_rounded,
                                  title: '字体大小',
                                  subtitle: '调整全局文字显示比例',
                                  trailingText:
                                      formatFontScaleLabel(widget.fontScale),
                                  onTap: _openFontScalePicker,
                                ),
                              ],
                            ),

                            settingsGroupHeader('数据与更多'),
                            settingsGroupedContainer(
                              children: [
                                settingsTileRow(
                                  icon: Icons.backup_outlined,
                                  title: '隐私与备份',
                                  subtitle: '导出或导入本地记录与图片',
                                  trailingText:
                                      formatBackupSummary(_lastBackup),
                                  trailingColor: backupOverdue
                                      ? palette.amberAccent
                                      : null,
                                  onTap: () => _push(
                                    DataBackupSubPage(
                                      db: widget.db,
                                      media: widget.media,
                                      initialLastBackupAt: _lastBackup,
                                      activeEntryCount: _activeEntries,
                                      onDataChanged: () async =>
                                          widget.onChanged(),
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.lock_outline_rounded,
                                  title: '隐私锁与安全',
                                  subtitle: '本机 PIN 锁与后台自动上锁',
                                  trailingText: _hasPin ? '已开启' : '未开启',
                                  onTap: () => _push(
                                    SecuritySubPage(
                                      db: widget.db,
                                      initialHasPin: _hasPin,
                                      onPinChanged: widget.onChanged,
                                      onLockNow: widget.onLockNow,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 62,
                                  color: palette.hairline,
                                ),
                                settingsTileRow(
                                  icon: Icons.grid_view_rounded,
                                  title: '全部工具与设置',
                                  subtitle: '热量参考表 · AI 模型 · 天气 · 回收站',
                                  onTap: _openToolsSheet,
                                ),
                              ],
                            ),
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
