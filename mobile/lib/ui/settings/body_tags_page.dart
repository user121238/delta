import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import '../widgets/delta_body_state_strip.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

class BodyTagsSubPage extends StatefulWidget {
  final AppDb db;
  final List<String> initialOptions;
  final VoidCallback onSaved;

  const BodyTagsSubPage({
    super.key,
    required this.db,
    required this.initialOptions,
    required this.onSaved,
  });

  @override
  State<BodyTagsSubPage> createState() => _BodyTagsSubPageState();
}

class _BodyTagsSubPageState extends State<BodyTagsSubPage> {
  late List<String> _options;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _options = List<String>.from(widget.initialOptions);
  }

  Future<void> _addTag() async {
    if (_busy) return;
    final added = await showDeltaBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      padding: EdgeInsets.zero,
      builder: (_) => _TagInputSheet(
        title: '新增状态标签',
        existingTags: _options,
      ),
    );
    if (added == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await widget.db.saveBodyTagOptions([..._options, added]);
      widget.onSaved();
      if (mounted) {
        setState(() => _options = next);
        showAppToast(context, '已添加标签「$added」');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '添加失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editTag(int index) async {
    if (_busy) return;
    final oldTag = _options[index];
    final renamed = await showDeltaBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      padding: EdgeInsets.zero,
      builder: (_) => _TagInputSheet(
        title: '编辑状态标签',
        initialValue: oldTag,
        existingTags: _options,
      ),
    );
    if (renamed == null || renamed == oldTag || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await widget.db.renameBodyTagOption(oldTag, renamed);
      widget.onSaved();
      if (mounted) {
        setState(() => _options = next);
        showAppToast(context, '已更新为「$renamed」');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '修改失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteTag(int index) async {
    if (_busy) return;
    final tag = _options[index];
    if (_options.length <= 1) {
      showAppToast(context, '至少保留 1 个状态标签', isError: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final palette = DeltaPalette.of(ctx);
        return AlertDialog(
          backgroundColor: palette.card,
          title: Text(
            '删除状态标签？',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          content: Text(
            '移除「$tag」后不再出现在快捷选项中；历史已标记日期的标签仍会保留。',
            style: TextStyle(fontSize: 13, color: palette.sub),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('取消', style: TextStyle(color: palette.sub)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: palette.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = List<String>.from(_options)..removeAt(index);
      final next = await widget.db.saveBodyTagOptions(updated);
      widget.onSaved();
      if (mounted) {
        setState(() => _options = next);
        showAppToast(context, '已删除标签「$tag」');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '删除失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreDefaults() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final merged = <String>[
        ..._options,
        for (final t in kBodyStateTags)
          if (!_options.contains(t)) t,
      ];
      final next = await widget.db.saveBodyTagOptions(merged);
      widget.onSaved();
      if (mounted) {
        setState(() => _options = next);
        showAppToast(context, '已补回全部默认标签');
      }
    } catch (e) {
      if (mounted) showAppToast(context, '恢复失败: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final missingDefaults = kBodyStateTags.any((t) => !_options.contains(t));
    return Scaffold(
      backgroundColor: palette.backdrop,
      appBar: settingsSubPageAppBar(
        context,
        title: '每日状态标签',
        actions: [
          IconButton(
            onPressed: _busy ? null : _addTag,
            tooltip: '新增标签',
            icon: Icon(Icons.add_rounded, size: 22, color: palette.ink),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 20, 7),
            child: Row(
              children: [
                Text(
                  '快捷标签（点击编辑）',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: palette.sub,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                if (missingDefaults)
                  TextButton(
                    onPressed: _busy ? null : _restoreDefaults,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    child: Text(
                      '恢复默认',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: palette.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          settingsGroupedContainer(
            children: [
              for (var i = 0; i < _options.length; i++) ...[
                () {
                  final tag = _options[i];
                  final style = resolveBodyStateTagStyle(tag, palette);
                  return InkWell(
                    onTap: _busy ? null : () => _editTag(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: style.bg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: style.border, width: 0.8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(style.icon, size: 14, color: style.fg),
                                const SizedBox(width: 5),
                                Text(
                                  tag,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: style.fg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: _busy ? null : () => _editTag(i),
                            tooltip: '编辑',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: palette.sub,
                            ),
                          ),
                          IconButton(
                            onPressed: _busy ? null : () => _deleteTag(i),
                            tooltip: '删除',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
                Divider(height: 1, indent: 16, color: palette.hairline),
              ],
              InkWell(
                onTap: _busy ? null : _addTag,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Row(
                    children: [
                      settingsIosIconTile(Icons.add_rounded),
                      const SizedBox(width: 12),
                      Text(
                        '新增状态标签',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: palette.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              '重命名会同步更新历史日期里的同名标签，首页和复盘实时生效。',
              style: TextStyle(fontSize: 12, height: 1.45, color: palette.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _TagInputSheet extends StatefulWidget {
  final String title;
  final String? initialValue;
  final List<String> existingTags;

  const _TagInputSheet({
    required this.title,
    this.initialValue,
    required this.existingTags,
  });

  @override
  State<_TagInputSheet> createState() => _TagInputSheetState();
}

class _TagInputSheetState extends State<_TagInputSheet> {
  late final TextEditingController _ctrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _ctrl.text.trim();
    if (val.isEmpty) {
      setState(() => _error = '请输入标签名称');
      return;
    }
    if (val != widget.initialValue && widget.existingTags.contains(val)) {
      setState(() => _error = '已存在同名标签');
      return;
    }
    Navigator.pop(context, val);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '建议 2~4 个字，最多 8 个字符',
            style: TextStyle(fontSize: 12, color: palette.sub),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLength: 8,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            style: TextStyle(fontSize: 15.5, color: palette.ink),
            decoration: InputDecoration(
              hintText: '例如：经期 / 饮酒 / 便秘',
              hintStyle: TextStyle(color: palette.muted),
              counterText: '',
              errorText: _error,
              filled: true,
              fillColor: palette.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                backgroundColor: palette.primaryCtaBg,
                foregroundColor: palette.onMainButton,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                '确定',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
