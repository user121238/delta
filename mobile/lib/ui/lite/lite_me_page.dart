import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../search_page.dart';
import '../settings/about_page.dart';
import '../settings/ai_model_page.dart';
import '../settings/body_tags_page.dart';
import '../settings/data_backup_page.dart';
import '../settings/food_calibration_page.dart';
import '../settings/food_catalog_page.dart';
import '../settings/personal_goal_page.dart';
import '../settings/security_page.dart';
import '../settings/trash_page.dart';
import '../settings/weather_page.dart';
import '../saved_meals_page.dart';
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
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onSwitchToFull;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final void Function(EntryItem entry)? onJumpToEntry;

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
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onSwitchToFull,
    required this.onChanged,
    this.onLockNow,
    this.onJumpToEntry,
  });

  @override
  State<LiteMePage> createState() => _LiteMePageState();
}

class _LiteMePageState extends State<LiteMePage> {
  int _calCount = 0;
  int _savedMealCount = 0;
  String _lastBackup = '';
  int _activeEntries = 0;
  bool _hasPin = false;
  AiConfig _ai = const AiConfig();

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    final results = await Future.wait([
      widget.db.countCalibratedFoods(),
      widget.db.getLastBackupAt(),
      widget.db.countActiveEntries(),
      widget.db.getLocalPinHash(),
      widget.db.getAiConfig(),
      widget.db.countSavedMeals(),
    ]);
    if (!mounted) return;
    final pin = results[3] as String?;
    setState(() {
      _calCount = results[0] as int;
      _lastBackup = results[1] as String;
      _activeEntries = results[2] as int;
      _hasPin = pin != null && pin.isNotEmpty;
      _ai = results[4] as AiConfig;
      _savedMealCount = results[5] as int;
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

  String _themeModeText(ThemeMode mode) => switch (mode) {
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
        ThemeMode.system => '跟随系统',
      };

  Future<void> _openToolsSheet() async {
    final action = await showDeltaBottomSheet<String>(
      context: context,
      isScrollControlled: false,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        Widget item(String id, IconData icon, String label) => InkWell(
              onTap: () => Navigator.pop(ctx, id),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                child: Row(
                  children: [
                    Icon(icon, size: 19, color: palette.ink),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(fontSize: 15, color: palette.ink),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 18, color: palette.muted),
                  ],
                ),
              ),
            );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '全部工具与设置',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 8),
            item('catalog', Icons.menu_book_outlined, '离线食物热量参考表'),
            item('search', Icons.search_rounded, '搜索历史记录'),
            item('tags', Icons.label_outline_rounded, '每日状态标签'),
            item('ai', Icons.auto_awesome_outlined, 'AI 模型设置'),
            item('weather', Icons.wb_sunny_outlined, '天气城市与节气'),
            item('security', Icons.lock_outline_rounded, '隐私锁与安全'),
            item('trash', Icons.delete_outline_rounded, '回收站'),
            item('about', Icons.info_outline_rounded, '关于 Delta'),
          ],
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'catalog':
        await _push(FoodCatalogSubPage(db: widget.db, onCalibrated: widget.onChanged));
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

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final gap = widget.latestWeightJin != null
        ? (widget.latestWeightJin! - widget.profile.targetWeightJin)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 36),
      children: [
        Text(
          '目标',
          style: TextStyle(fontSize: 12, color: palette.muted, letterSpacing: 0.5),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              formatWeightNum(widget.profile.targetWeightJin),
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                color: palette.ink,
                letterSpacing: -0.6,
                fontFeatures: kTabularFigures,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              gap == null
                  ? weightUnitLabel
                  : gap <= 0
                      ? '$weightUnitLabel · 已达成'
                      : '$weightUnitLabel · 还有 ${formatWeightDeltaNum(gap)} $weightUnitLabel',
              style: TextStyle(
                fontSize: 14,
                color: palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '一切记录只保存在你的手机里，没有云端账号，也没有排行榜。',
          style: TextStyle(fontSize: 13, height: 1.55, color: palette.sub),
        ),

        const SizedBox(height: 22),
        // Prominent One-Tap Mode Switch Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: palette.amberSoftBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前：轻量版',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '需要周条、宏量进度卡、多选餐盘或完整设置时，随时一键切回',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: palette.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: widget.onSwitchToFull,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      '切完整版',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.onInk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: palette.hairline),
              const SizedBox(height: 10),
              InkWell(
                onTap: _pickVoice,
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    Text(
                      '说话风格：${widget.voiceStyle.label}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '更换 ›',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.amberAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),
        _row(
          palette,
          title: '外观与主题',
          subtitle: '${widget.themeStyle.label} · ${_themeModeText(widget.themeMode)}',
          trailing: '切换',
          onTap: _openAppearanceSheet,
        ),
        _row(
          palette,
          title: '每日节奏与预算',
          subtitle: widget.profile.budgetConfirmed
              ? '基础 ${widget.profile.dailyCalorieBudget} kcal · 运动折算 ${(widget.profile.exerciseBonusRatio * 100).round()}%'
              : '预算待确认 · 运动折算 ${(widget.profile.exerciseBonusRatio * 100).round()}%',
          trailing: widget.profile.budgetConfirmed ? '调整' : '去确认',
          onTap: () => _push(
            PersonalGoalSubPage(
              db: widget.db,
              initialProfile: widget.profile,
              latestWeightJin: widget.latestWeightJin,
              onSaved: widget.onChanged,
            ),
          ),
        ),
        _row(
          palette,
          title: '常用餐',
          subtitle: '离线一键复用固定搭配，已存 $_savedMealCount 份',
          trailing: '管理',
          onTap: () => _push(
            SavedMealsManagePage(db: widget.db, onChanged: widget.onChanged),
          ),
        ),
        _row(
          palette,
          title: '我记住的常吃菜',
          subtitle: '你改过一次，我就悄悄记住了 $_calCount 样',
          trailing: '查看',
          onTap: () => _push(
            FoodCalibrationSubPage(db: widget.db, onChanged: widget.onChanged),
          ),
        ),
        _row(
          palette,
          title: '隐私与备份',
          subtitle: _hasPin ? 'PIN 锁已开启 · 随时导出 ZIP 备份' : '未设密码锁 · 建议定期备份',
          trailing: '备份',
          onTap: () => _push(
            DataBackupSubPage(
              db: widget.db,
              media: widget.media,
              initialLastBackupAt: _lastBackup,
              activeEntryCount: _activeEntries,
              onDataChanged: () async => widget.onChanged(),
            ),
          ),
        ),
        _row(
          palette,
          title: '全部工具与设置',
          subtitle: '食物热量表 · 搜索 · AI 模型 · 回收站',
          trailing: '展开',
          onTap: _openToolsSheet,
          isLast: true,
        ),
      ],
    );
  }

  Widget _row(
    DeltaPalette palette, {
    required String title,
    required String subtitle,
    required String trailing,
    required VoidCallback onTap,
    bool isLast = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          border: isLast ? null : Border(bottom: BorderSide(color: palette.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12.5, color: palette.sub),
                  ),
                ],
              ),
            ),
            Text(
              '$trailing ›',
              style: TextStyle(fontSize: 12.5, color: palette.muted),
            ),
          ],
        ),
      ),
    );
  }
}
