import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_db.dart';
import '../data/backup_service.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import '../services/ai_client.dart';
import 'widgets/shared_widgets.dart';

part 'settings_subpages.dart';

class SettingsPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onChanged;
  final VoidCallback? onLockNow;
  final int refreshSignal;

  const SettingsPage({
    super.key,
    required this.db,
    required this.media,
    required this.onChanged,
    this.onLockNow,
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
          // Sticky Top Header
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
                      _groupHeader('档案与智能'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.track_changes_outlined,
                            iconBg: kCobaltAccent,
                            title: '个人目标与偏好',
                            subtitle: '目标体重与每日预算',
                            trailingText:
                                '${_profile.targetWeightJin.toStringAsFixed(1)}斤 · ${_profile.dailyCalorieBudget} kcal',
                            onTap: () => _pushSubPage(
                              _PersonalGoalSubPage(
                                db: widget.db,
                                initialProfile: _profile,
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
                              _AiModelSubPage(
                                db: widget.db,
                                initialAi: _ai,
                                onSaved: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      _groupHeader('数据与恢复'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.cloud_sync_outlined,
                            iconBg: kEmeraldAccent,
                            title: '数据同步与备份',
                            subtitle: 'PBEM00 同步与离线备份',
                            trailingText: _syncHostSummary(),
                            onTap: () => _pushSubPage(
                              _DataSyncBackupSubPage(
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
                              _TrashSubPage(
                                db: widget.db,
                                media: widget.media,
                                onDataChanged: widget.onChanged,
                              ),
                            ),
                          ),
                        ],
                      ),

                      _groupHeader('安全与隐私'),
                      _groupedContainer(
                        children: [
                          _categoryRow(
                            icon: Icons.lock_outline_rounded,
                            iconBg: kInk,
                            title: '隐私锁与安全',
                            subtitle: '4 位 PIN 进入验证',
                            trailingText: _hasPin ? '已开启' : '未开启',
                            onTap: () => _pushSubPage(
                              _SecuritySubPage(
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
            _iosIconTile(icon, iconBg),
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

// ═══════════════════════════════════════════════════════════════════════════
// Shared Settings Visual Helpers (iOS Inset Grouped Card Style)
// ═══════════════════════════════════════════════════════════════════════════

Widget _iosIconTile(IconData icon, Color bgColor) {
  return Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: bgColor,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Icon(icon, size: 16, color: Colors.white),
  );
}

Widget _groupHeader(String title) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: kSub,
        letterSpacing: 0.2,
      ),
    ),
  );
}

Widget _groupedContainer({required List<Widget> children}) {
  return Container(
    margin: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: kCanvas,
      borderRadius: BorderRadius.circular(14),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

Widget _singleLineCell(
  String label,
  TextEditingController ctrl, {
  String? hint,
  bool boldValue = false,
  bool obscure = false,
  int maxLines = 1,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          obscureText: obscure,
          maxLines: obscure ? 1 : maxLines,
          style: TextStyle(
            fontSize: 16,
            height: maxLines > 1 ? 1.5 : 1.25,
            fontWeight: boldValue ? FontWeight.w500 : FontWeight.w400,
            color: kInk,
            fontFeatures: kTabularFigures,
          ),
          decoration: InputDecoration.collapsed(
            hintText: hint ?? '',
            hintStyle: const TextStyle(fontSize: 14.5, color: kMuted),
          ),
        ),
      ],
    ),
  );
}

Widget _navRow({
  required String title,
  required Widget trailing,
  required VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: const TextStyle(fontSize: 15, color: kInk)),
          trailing,
        ],
      ),
    ),
  );
}

Widget _readOnlyKvRow({
  required String label,
  required String value,
  bool boldValue = false,
  bool placeholder = false,
  VoidCallback? onTap,
}) {
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 13, 14, 13),
      child: Row(
        children: [
          SizedBox(
            width: 108,
            child: Text(label, style: const TextStyle(fontSize: 14.5, color: kSub)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: boldValue ? FontWeight.w600 : FontWeight.w500,
                color: placeholder ? kMuted : kInk,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 18, color: kMuted),
          ],
        ],
      ),
    ),
  );
}

String _maskSecret(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '未配置';
  if (s.length <= 8) return '••••••••';
  return '${s.substring(0, 4)}••••${s.substring(s.length - 4)}';
}

PreferredSizeWidget _subPageAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
}) {
  return AppBar(
    backgroundColor: kCanvas,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.chevron_left_rounded, size: 26, color: kInk),
      tooltip: '返回',
    ),
    title: Text(
      title,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: kInk,
      ),
    ),
    actions: actions,
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: kHairline),
    ),
  );
}

PreferredSizeWidget _editSubPageAppBar(
  BuildContext context, {
  required String title,
  required bool busy,
  required VoidCallback onSave,
}) {
  return AppBar(
    backgroundColor: kCanvas,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    leadingWidth: 68,
    leading: TextButton(
      onPressed: busy ? null : () => Navigator.of(context).pop(),
      child: const Text('取消', style: TextStyle(fontSize: 15, color: kSub)),
    ),
    centerTitle: true,
    title: Text(
      title,
      style: const TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: kInk,
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : onSave,
        child: busy
            ? const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2, color: kCobaltAccent),
              )
            : const Text(
                '保存',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: kCobaltAccent,
                ),
              ),
      ),
    ],
    bottom: const PreferredSize(
      preferredSize: Size.fromHeight(1),
      child: Divider(height: 1, color: kHairline),
    ),
  );
}
