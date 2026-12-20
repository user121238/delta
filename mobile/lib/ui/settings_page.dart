import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import 'settings/ai_model_page.dart';
import 'settings/data_sync_page.dart';
import 'settings/personal_goal_page.dart';
import 'settings/security_page.dart';
import 'settings/settings_shared.dart';
import 'settings/trash_page.dart';
import 'widgets/shared_widgets.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final double? latestWeightJin;
  final int refreshSignal;

  const SettingsPage({
    super.key,
    required this.db,
    required this.media,
    required this.onChanged,
    this.onLockNow,
    this.latestWeightJin,
    this.refreshSignal = 0,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  UserProfile _profile = const UserProfile();
  AiConfig _ai = const AiConfig();
  SyncConfig _sync = const SyncConfig();
  bool _hasPin = false;
  int _trashCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshSignal != oldWidget.refreshSignal) {
      _load();
    }
  }

  Future<void> _load() async {
    final results = await Future.wait([
      widget.db.getProfile(),
      widget.db.getAiConfig(),
      widget.db.getLocalPinHash(),
      widget.db.getSyncConfig(),
      widget.db.getDeletedEntries(limit: 100),
    ]);
    if (!mounted) return;
    final pinHash = results[2] as String?;
    final trash = results[4] as List<EntryItem>;
    setState(() {
      _profile = results[0] as UserProfile;
      _ai = results[1] as AiConfig;
      _hasPin = pinHash != null && pinHash.isNotEmpty;
      _sync = results[3] as SyncConfig;
      _trashCount = trash.length;
      _loading = false;
    });
  }

  Future<void> _pushSubPage(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => page),
    );
    await _load();
  }

  String _syncHostSummary() {
    final raw = _sync.serverUrl.trim();
    if (raw.isEmpty) return '离线 zip 备份';
    final uri = Uri.tryParse(raw);
    final host = (uri != null && uri.host.isNotEmpty) ? uri.host : raw;
    return host;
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
            decoration: const BoxDecoration(
              color: kCanvas,
              border: Border(bottom: BorderSide(color: kHairline)),
            ),
            child: Row(
              children: [
                const Text(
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
                    icon: const Icon(Icons.lock_outline_rounded, size: 20, color: kSub),
                  ),
              ],
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
                : ListView(
                    padding: const EdgeInsets.only(top: 4, bottom: 36),
                    children: [
                      settingsGroupHeader('档案与智能'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.track_changes_outlined,
                            iconBg: kCobaltAccent,
                            title: '个人目标与偏好',
                            subtitle: '目标体重、代谢与每日预算',
                            trailingText:
                                '${_profile.targetWeightJin.toStringAsFixed(1)}斤 · ${_profile.dailyCalorieBudget} kcal',
                            onTap: () => _pushSubPage(
                              PersonalGoalSubPage(
                                db: widget.db,
                                initialProfile: _profile,
                                latestWeightJin: widget.latestWeightJin,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                          const Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.auto_awesome_outlined,
                            iconBg: kIndigoAccent,
                            title: 'AI 模型设置',
                            subtitle: hasKey ? '已配置 API Key' : '未配置 API Key',
                            trailingText: aiModelTitle,
                            onTap: () => _pushSubPage(
                              AiModelSubPage(
                                db: widget.db,
                                initialAi: _ai,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      settingsGroupHeader('数据与恢复'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.cloud_sync_outlined,
                            iconBg: kEmeraldAccent,
                            title: '数据同步与备份',
                            subtitle: '家庭服务器同步与离线备份',
                            trailingText: _syncHostSummary(),
                            onTap: () => _pushSubPage(
                              DataSyncBackupSubPage(
                                db: widget.db,
                                media: widget.media,
                                initialSync: _sync,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                          const Divider(height: 1, indent: 56, color: kHairline),
                          _categoryRow(
                            icon: Icons.delete_outline_rounded,
                            iconBg: kSub,
                            title: '回收站',
                            subtitle: '最近删除记录可恢复',
                            trailingText: '$_trashCount 条',
                            onTap: () => _pushSubPage(
                              TrashSubPage(
                                db: widget.db,
                                media: widget.media,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      settingsGroupHeader('安全与隐私'),
                      settingsGroupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.lock_outline_rounded,
                            iconBg: kInk,
                            title: '隐私锁与安全',
                            subtitle: 'PIN 进入与后台自动上锁',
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
                  ),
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
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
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
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: kMuted),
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
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 19, color: kMuted),
          ],
        ),
      ),
    );
  }
}
