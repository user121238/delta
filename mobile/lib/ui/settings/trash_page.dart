import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'settings_shared.dart';

class TrashSubPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final VoidCallback onDataChanged;

  const TrashSubPage({
    super.key,
    required this.db,
    required this.media,
    required this.onDataChanged,
  });

  @override
  State<TrashSubPage> createState() => _TrashSubPageState();
}

class _TrashSubPageState extends State<TrashSubPage> {
  List<EntryItem> _items = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.db.getDeletedEntries(limit: 200);
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空回收站？', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(
          '将彻底删除全部 ${_items.length} 条记录及其未被引用的本地图片，不可恢复。',
          style: const TextStyle(fontSize: 13, color: kSub),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: kDanger),
            child: const Text('彻底清空'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      for (final item in _items) {
        await widget.db.purgeEntry(item.id);
      }
      widget.media.cleanupOrphanFiles(
        await widget.db.getAllReferencedMediaUrls(),
      );
      widget.onDataChanged();
      await _reload();
      if (mounted) {
        showAppToast(context, '已清空回收站');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreItem(EntryItem item) async {
    setState(() => _busy = true);
    try {
      await widget.db.restoreEntry(item.id);
      widget.onDataChanged();
      await _reload();
      if (mounted) {
        showAppToast(context, '已恢复记录');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _purgeItem(EntryItem item) async {
    setState(() => _busy = true);
    try {
      await widget.db.purgeEntry(item.id);
      widget.media.cleanupOrphanFiles(
        await widget.db.getAllReferencedMediaUrls(),
      );
      widget.onDataChanged();
      await _reload();
      if (mounted) {
        showAppToast(context, '已彻底删除');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _kindLabel(String kind) => switch (kind) {
        EntryKinds.meal => '饮食',
        EntryKinds.workout => '运动',
        EntryKinds.weight => '体重',
        _ => '随记',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: settingsSubPageAppBar(
        context,
        title: '回收站 (${_items.length})',
        actions: [
          if (_items.isNotEmpty)
            TextButton(
              onPressed: _busy ? null : _clearAll,
              child: const Text(
                '清空',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: kDanger),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
          : _items.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 36, color: kMuted),
                      SizedBox(height: 10),
                      Text(
                        '回收站为空',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: kSub),
                      ),
                      SizedBox(height: 4),
                      Text(
                        '在时间线删除的记录会暂存在这里',
                        style: TextStyle(fontSize: 12.5, color: kMuted),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final item = _items[idx];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: kCanvas,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.summary,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${item.occurredDate} · ${_kindLabel(item.kind)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: kMuted,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy ? null : () => _restoreItem(item),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kInk,
                                    backgroundColor: kSurface,
                                    side: const BorderSide(color: kHairline),
                                    minimumSize: const Size(0, 40),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('恢复记录', style: TextStyle(fontSize: 13)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: _busy ? null : () => _purgeItem(item),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: kDanger,
                                    minimumSize: const Size(0, 40),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('彻底删除', style: TextStyle(fontSize: 13)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
