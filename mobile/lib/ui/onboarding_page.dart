import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import 'settings/data_backup_page.dart';
import 'settings/personal_goal_page.dart';
import 'widgets/shared_widgets.dart';

/// Non-blocking first-run onboarding screen.
/// Never requires body stats, calorie budget, or AI API Key before recording.
class OnboardingPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final String initialWeightUnit;
  final UserProfile initialProfile;
  final ValueChanged<String>? onWeightUnitChanged;
  final Future<void> Function() onFinished;

  const OnboardingPage({
    super.key,
    required this.db,
    required this.media,
    required this.initialWeightUnit,
    required this.initialProfile,
    this.onWeightUnitChanged,
    required this.onFinished,
  });

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  late String _unit;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _unit = widget.initialWeightUnit == 'kg' ? 'kg' : 'jin';
  }

  Future<void> _selectUnit(String unit) async {
    if (_unit == unit || _busy) return;
    setState(() => _unit = unit);
    await widget.db.saveWeightUnitSetting(unit);
    setDeltaWeightUnit(unit);
    widget.onWeightUnitChanged?.call(unit);
  }

  Future<void> _complete({bool openGoals = false, bool openBackup = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.db.saveWeightUnitSetting(_unit);
      await widget.db.saveOnboardingCompleted(true);
      if (!mounted) return;
      if (openGoals) {
        final latestProfile = await widget.db.getProfile();
        if (!mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => PersonalGoalSubPage(
              db: widget.db,
              initialProfile: latestProfile,
              onSaved: () {},
            ),
          ),
        );
      } else if (openBackup) {
        final lastBackup = await widget.db.getLastBackupAt();
        final activeCount = await widget.db.countActiveEntries();
        if (!mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => DataBackupSubPage(
              db: widget.db,
              media: widget.media,
              initialLastBackupAt: lastBackup,
              activeEntryCount: activeCount,
              onDataChanged: () {},
            ),
          ),
        );
      }
      await widget.onFinished();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const DeltaLogoBadge(size: 28),
                  const SizedBox(width: 10),
                  Text(
                    'Delta · 轻迹',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _busy ? null : () => _complete(),
                    child: Text('跳过', style: TextStyle(color: palette.sub)),
                  ),
                ],
              ),
              const SizedBox(height: 36),
              Text(
                '记下三餐与风，\n静候微小的改变。',
                style: TextStyle(
                  fontSize: 28,
                  height: 1.32,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '所有记录保存在本机，无需账号、身体信息或 API Key。未确认预算前只展示实测摄入与运动，不虚构剩余额度。',
                style: TextStyle(fontSize: 14, height: 1.6, color: palette.sub),
              ),
              const SizedBox(height: 28),
              Text(
                '常用体重单位',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.sub),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('斤')),
                      selected: _unit == 'jin',
                      onSelected: (_) => _selectUnit('jin'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('公斤 (kg)')),
                      selected: _unit == 'kg',
                      onSelected: (_) => _selectUnit('kg'),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: _busy ? null : () => _complete(),
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.ink,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    '直接开始记录',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.onInk,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => _complete(openGoals: true),
                      child: const Text('先设单位和目标'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => _complete(openBackup: true),
                      child: const Text('导入已有备份'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
