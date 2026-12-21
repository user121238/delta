import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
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
    final added = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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
    final renamed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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
      builder: (ctx) => AlertDialog(
        title: const Text('删除状态标签？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(
          '移除「$tag」后不再出现在时间线快捷选项中；历史已打卡日期的标签仍会保留。',
          style: const TextStyle(fontSize: 13, color: kSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('删除'),
          ),
        ],
      ),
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
    final missingDefaults = kBodyStateTags.any((t) => !_options.contains(t));
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(
        context,
        title: '每日状态标签',
        actions: [
          IconButton(
            onPressed: _busy ? null : _addTag,
            tooltip: '新增标签',
            icon: const Icon(Icons.add_rounded, size: 22, color: kInk),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 36),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 20, 7),
            child: Row(
              children: [
                const Text(
                  '快捷标签（点击编辑）',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: kSub,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                if (missingDefaults)
                  GestureDetector(
                    onTap: _busy ? null : _restoreDefaults,
                    child: const Text(
                      '恢复默认',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: kCobaltAccent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          settingsGroupedContainer(
            children: [
              for (var i = 0; i < _options.length; i++) ...[
                InkWell(
                  onTap: _busy ? null : () => _editTag(i),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _options[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: kInk,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _busy ? null : () => _editTag(i),
                          tooltip: '编辑',
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.edit_outlined, size: 17, color: kSub),
                        ),
                        IconButton(
                          onPressed: _busy ? null : () => _deleteTag(i),
                          tooltip: '删除',
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: kMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, indent: 20, color: kHairline),
              ],
              InkWell(
                onTap: _busy ? null : _addTag,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Row(
                    children: [
                      settingsIosIconTile(Icons.add_rounded, kCobaltAccent),
                      const SizedBox(width: 12),
                      const Text(
                        '新增状态标签',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: kCobaltAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              '重命名标签会同步更新历史日期中已选的同名标签，并实时显示在时间线卡片底部。',
              style: TextStyle(fontSize: 12, height: 1.45, color: kMuted),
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
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: kHairline,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            widget.title,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: kInk),
          ),
          const SizedBox(height: 4),
          const Text('建议 2~4 个字，最多 8 个字符', style: TextStyle(fontSize: 12, color: kSub)),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLength: 8,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 15.5, color: kInk),
            decoration: InputDecoration(
              hintText: '例如：经期 / 饮酒 / 便秘',
              counterText: '',
              errorText: _error,
              filled: true,
              fillColor: kSurface,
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
                backgroundColor: kInk,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
