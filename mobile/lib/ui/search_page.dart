import 'dart:async';
import 'package:flutter/material.dart';
import '../data/app_db.dart';
import '../data/media_store.dart';
import '../models/delta_models.dart';
import 'entry_detail_page.dart';
import 'widgets/shared_widgets.dart';

class SearchPage extends StatefulWidget {
  final AppDb db;
  final MediaStore media;
  final Future<void> Function() onDataChanged;
  final void Function(EntryItem entry)? onJumpToTimeline;

  const SearchPage({
    super.key,
    required this.db,
    required this.media,
    required this.onDataChanged,
    this.onJumpToTimeline,
  });

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _queryCtrl = TextEditingController();
  Timer? _debounce;
  String _kind = 'all';
  bool _loading = true;
  List<EntryItem> _results = const [];

  static const _quickKeywords = ['早餐', '骑行', '鸡腿', '米饭', '咖啡', '高钠', '睡眠'];

  @override
  void initState() {
    super.initState();
    _runSearch();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _runSearch);
  }

  Future<void> _runSearch() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final list = await widget.db.searchEntries(
      _queryCtrl.text,
      kind: _kind == 'all' ? null : _kind,
      limit: 120,
    );
    if (!mounted) return;
    setState(() {
      _results = list;
      _loading = false;
    });
  }

  Future<void> _openDetail(EntryItem entry) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EntryDetailPage(
          db: widget.db,
          media: widget.media,
          initialEntry: entry,
          onChanged: () async {
            await widget.onDataChanged();
            await _runSearch();
          },
        ),
      ),
    );
  }

  Color _dotColor(String kind) => switch (kind) {
        EntryKinds.meal => kAmberAccent,
        EntryKinds.workout => kCobaltAccent,
        EntryKinds.weight => kIndigoAccent,
        _ => kInk,
      };

  String _metricText(EntryItem e) {
    if (e.kind == EntryKinds.meal && e.kcal > 0) return '${e.kcal} kcal';
    if (e.kind == EntryKinds.workout && e.activeKcal > 0) return '${e.activeKcal} kcal';
    if (e.kind == EntryKinds.weight && e.jin != null) return '${e.jin!.toStringAsFixed(1)} 斤';
    if (e.sleepHours != null && e.sleepHours! > 0) return '${e.sleepHours} h';
    return '';
  }

  String _snippetText(EntryItem e) {
    if (e.kind == EntryKinds.meal && e.mealItems.isNotEmpty) {
      return e.mealItems.map((m) => m.name).join(' · ');
    }
    if (e.kind == EntryKinds.workout) {
      final parts = <String>[
        if (e.distanceKm != null && e.distanceKm! > 0) '${e.distanceKm!.toStringAsFixed(1)} km',
        if (e.durationMin != null && e.durationMin! > 0) '${e.durationMin} 分钟',
        if (e.avgHr != null && e.avgHr! > 0) '均心率 ${e.avgHr}',
      ];
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    if (e.rawText.trim().isNotEmpty && e.rawText.trim() != e.summary.trim()) {
      return e.rawText.trim();
    }
    return e.aiComment.trim();
  }

  @override
  Widget build(BuildContext context) {
    final query = _queryCtrl.text.trim();
    return Scaffold(
      backgroundColor: kBackdrop,
      appBar: AppBar(
        backgroundColor: kCanvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: '返回',
          icon: const Icon(Icons.chevron_left_rounded, size: 26, color: kInk),
        ),
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            controller: _queryCtrl,
            autofocus: true,
            onChanged: _onQueryChanged,
            onSubmitted: (_) => _runSearch(),
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 15.5, color: kInk),
            decoration: InputDecoration(
              hintText: '搜索食物、运动、日期或备注…',
              hintStyle: const TextStyle(fontSize: 14.5, color: kMuted),
              filled: true,
              fillColor: kSurface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              prefixIcon: const Icon(Icons.search_rounded, size: 19, color: kMuted),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _queryCtrl.clear();
                        _runSearch();
                      },
                      icon: const Icon(Icons.close_rounded, size: 17, color: kMuted),
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: kHairline),
        ),
      ),
      body: Column(
        children: [
          // Kind filter bar
          Container(
            color: kCanvas,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final item in const [
                          ('all', '全部'),
                          (EntryKinds.meal, '饮食'),
                          (EntryKinds.workout, '运动'),
                          (EntryKinds.weight, '体重'),
                          (EntryKinds.note, '随记'),
                        ]) ...[
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              onTap: () {
                                if (_kind != item.$1) {
                                  setState(() => _kind = item.$1);
                                  _runSearch();
                                }
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _kind == item.$1 ? kInk : kSurface,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  item.$2,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: _kind == item.$1 ? FontWeight.w600 : FontWeight.w500,
                                    color: _kind == item.$1 ? Colors.white : kSub,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_results.length} 条',
                  style: const TextStyle(
                    fontSize: 12,
                    color: kMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: kHairline),

          if (query.isEmpty)
            Container(
              width: double.infinity,
              color: kCanvas,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final kw in _quickKeywords)
                    InkWell(
                      onTap: () {
                        _queryCtrl.text = kw;
                        _queryCtrl.selection = TextSelection.collapsed(offset: kw.length);
                        _runSearch();
                      },
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: kSurface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: kHairline),
                        ),
                        child: Text(kw, style: const TextStyle(fontSize: 12, color: kSub)),
                      ),
                    ),
                ],
              ),
            ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: kInk, strokeWidth: 2))
                : _results.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.search_off_rounded, size: 36, color: kMuted),
                            const SizedBox(height: 10),
                            Text(
                              query.isEmpty ? '暂无记录' : '未找到与「$query」相关的记录',
                              style: const TextStyle(fontSize: 14.5, color: kSub),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        itemCount: _results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final entry = _results[idx];
                          final timeStr = entry.occurredAt.length >= 16
                              ? entry.occurredAt.substring(11, 16)
                              : '';
                          final metric = _metricText(entry);
                          final snippet = _snippetText(entry);

                          return Material(
                            color: kCanvas,
                            borderRadius: BorderRadius.circular(14),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _openDetail(entry),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                width: 7,
                                                height: 7,
                                                decoration: BoxDecoration(
                                                  color: _dotColor(entry.kind),
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                '${entry.occurredDate} $timeStr',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: kMuted,
                                                  fontFeatures: kTabularFigures,
                                                ),
                                              ),
                                              const Spacer(),
                                              if (metric.isNotEmpty)
                                                Text(
                                                  metric,
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: _dotColor(entry.kind),
                                                    fontFeatures: kTabularFigures,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            entry.summary,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: kInk,
                                            ),
                                          ),
                                          if (snippet.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              snippet,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                height: 1.4,
                                                color: kSub,
                                              ),
                                            ),
                                          ],
                                          if (widget.onJumpToTimeline != null) ...[
                                            const SizedBox(height: 8),
                                            GestureDetector(
                                              onTap: () {
                                                Navigator.of(context).pop();
                                                widget.onJumpToTimeline!(entry);
                                              },
                                              child: const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.calendar_today_outlined,
                                                    size: 12,
                                                    color: kCobaltAccent,
                                                  ),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    '在时间线定位',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w500,
                                                      color: kCobaltAccent,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (entry.mediaUrls.isNotEmpty) ...[
                                      const SizedBox(width: 12),
                                      LocalMediaThumb(
                                        media: widget.media,
                                        relativeUrl: entry.mediaUrls.first,
                                        galleryUrls: entry.mediaUrls,
                                        size: 52,
                                        borderRadius: 10,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
