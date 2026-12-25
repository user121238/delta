import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/food_catalog.dart';
import 'shared_widgets.dart';

sealed class OfflineFoodDecision {
  const OfflineFoodDecision();
}

final class OfflineFoodConfirmed extends OfflineFoodDecision {
  final OfflineFoodCandidate candidate;
  final String summary;
  final Map<String, dynamic> payload;
  final String aiComment;

  const OfflineFoodConfirmed({
    required this.candidate,
    required this.summary,
    required this.payload,
    required this.aiComment,
  });
}

final class OfflineFoodKeepNoteOnly extends OfflineFoodDecision {
  const OfflineFoodKeepNoteOnly();
}

Future<OfflineFoodDecision?> showOfflineFoodCandidateSheet(
  BuildContext context, {
  required String rawText,
  required String targetDate,
  required List<OfflineFoodCandidate> candidates,
}) {
  return showDeltaBottomSheet<OfflineFoodDecision>(
    context: context,
    builder: (_) => _OfflineFoodCandidateBody(
      rawText: rawText,
      targetDate: targetDate,
      candidates: candidates,
    ),
  );
}

class _OfflineFoodCandidateBody extends StatefulWidget {
  final String rawText;
  final String targetDate;
  final List<OfflineFoodCandidate> candidates;

  const _OfflineFoodCandidateBody({
    required this.rawText,
    required this.targetDate,
    required this.candidates,
  });

  @override
  State<_OfflineFoodCandidateBody> createState() => _OfflineFoodCandidateBodyState();
}

class _OfflineFoodCandidateBodyState extends State<_OfflineFoodCandidateBody> {
  int _selectedIdx = 0;
  int _unitIdx = 0;
  double _count = 1.0;
  bool _customMode = false;
  bool _submitted = false;
  final _customCtrl = TextEditingController();
  String? _error;

  OfflineFoodCandidate get _active => widget.candidates[_selectedIdx];

  @override
  void initState() {
    super.initState();
    _syncDefaultsForActive();
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  void _syncDefaultsForActive() {
    _unitIdx = 0;
    _count = 1.0;
    _error = null;
    if (_active.hasReliableUnit) {
      _customMode = false;
      _customCtrl.text = _active.isCalibrated ? '1' : '100';
    } else {
      _customMode = true;
      _customCtrl.text = '100';
    }
  }

  void _finish(OfflineFoodDecision decision) {
    if (_submitted) return;
    _submitted = true;
    Navigator.of(context).pop(decision);
  }

  void _confirm() {
    if (_submitted) return;
    final active = _active;
    double? customGrams;
    var count = _count;
    if (_customMode) {
      final parsed = double.tryParse(_customCtrl.text.trim());
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        setState(() => _error = active.isCalibrated ? '请输入大于 0 的份数' : '请输入大于 0 的克数');
        return;
      }
      if (active.isCalibrated) {
        count = parsed;
      } else {
        customGrams = parsed;
      }
    }

    final est = active.estimate(
      count: count,
      unit: (!active.isCalibrated && active.units.isNotEmpty)
          ? active.units[_unitIdx.clamp(0, active.units.length - 1)]
          : null,
      customGrams: customGrams,
    );
    final summary = '${active.name} ${est.amountLabel}';
    final brand = active.calibratedFood?.brandOrSpec.trim() ?? '';
    final payload = <String, dynamic>{
      'kcal': est.kcal,
      if (est.protein != null) 'protein_g': est.protein,
      if (est.carbs != null) 'carbs_g': est.carbs,
      if (est.fat != null) 'fat_g': est.fat,
      'source': active.sourceLabel,
      'items': [
        {
          'name': active.name,
          if (brand.isNotEmpty) 'brand_or_spec': brand,
          'amount': est.amountLabel,
          'kcal': est.kcal,
          if (est.protein != null) 'protein_g': est.protein,
          if (est.carbs != null) 'carbs_g': est.carbs,
          if (est.fat != null) 'fat_g': est.fat,
          'source': active.sourceLabel,
        },
      ],
    };
    _finish(
      OfflineFoodConfirmed(
        candidate: active,
        summary: summary,
        payload: payload,
        aiComment: '来源：${active.sourceLabel} · ${est.conversionNote}',
      ),
    );
  }

  String _unitBtnLabel(OfflineFoodCandidate cand, double count) {
    final c = FoodCatalog.formatNumber(count);
    if (cand.isCalibrated) return '$c 份';
    final unit = cand.units[_unitIdx.clamp(0, cand.units.length - 1)];
    final baseUnit = unit.label.replaceAll(RegExp(r'\(.*?\)'), '');
    return '$c $baseUnit';
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final active = _active;
    final customParsed = _customMode ? double.tryParse(_customCtrl.text.trim()) : null;
    final preview = (!_customMode || (customParsed != null && customParsed > 0))
        ? active.estimate(
            count: _customMode && active.isCalibrated ? customParsed! : _count,
            unit: (!active.isCalibrated && active.units.isNotEmpty)
                ? active.units[_unitIdx.clamp(0, active.units.length - 1)]
                : null,
            customGrams: _customMode && !active.isCalibrated ? customParsed : null,
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.candidates.length > 1
              ? '找到 ${widget.candidates.length} 个候选，请确认'
              : '找到 ${active.name}，请确认份量',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.ink),
        ),
        const SizedBox(height: 4),
        Text(
          '记入日期：${widget.targetDate} · 原话：${widget.rawText}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: palette.sub),
        ),
        const SizedBox(height: 12),

        // Candidate list (shows source & disambiguates same-name entries)
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 160),
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < widget.candidates.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  _candidateTile(palette, i, widget.candidates[i]),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Portion choices
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (active.hasReliableUnit) ...[
              for (final preset in const [1.0, 2.0])
                ChoiceChip(
                  label: Text(_unitBtnLabel(active, preset)),
                  selected: !_customMode && (_count - preset).abs() < 0.01,
                  onSelected: (_) => setState(() {
                    _customMode = false;
                    _count = preset;
                    _error = null;
                  }),
                ),
            ],
            ChoiceChip(
              label: Text(active.isCalibrated ? '自定义份数' : '自定义克数'),
              selected: _customMode,
              onSelected: (_) => setState(() {
                _customMode = true;
                _error = null;
              }),
            ),
          ],
        ),

        if (_customMode) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _customCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            onChanged: (_) => setState(() => _error = null),
            style: TextStyle(fontSize: 15, color: palette.ink, fontFeatures: kTabularFigures),
            decoration: InputDecoration(
              isDense: true,
              labelText: active.isCalibrated ? '输入份数（例如 1.5）' : '输入可食克数（g）',
              suffixText: active.isCalibrated ? '份' : 'g',
              filled: true,
              fillColor: palette.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(_error!, style: TextStyle(fontSize: 12.5, color: palette.danger)),
        ],

        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '来源：${active.sourceLabel} · ${active.basisText}',
                style: TextStyle(fontSize: 12, color: palette.sub),
              ),
              const SizedBox(height: 4),
              Text(
                preview != null
                    ? '预计 ${preview.kcal} kcal · ${preview.conversionNote}'
                    : '请输入有效份量以计算热量',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _submitted ? null : () => _finish(const OfflineFoodKeepNoteOnly()),
                child: const Text('仅存原话'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _submitted ? null : _confirm,
                style: FilledButton.styleFrom(backgroundColor: palette.ink),
                child: Text('确认记入', style: TextStyle(color: palette.onInk)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: _submitted ? null : () => Navigator.of(context).pop(null),
            child: Text('取消（不写入）', style: TextStyle(fontSize: 12.5, color: palette.muted)),
          ),
        ),
      ],
    );
  }

  Widget _candidateTile(DeltaPalette palette, int idx, OfflineFoodCandidate cand) {
    final selected = idx == _selectedIdx;
    return InkWell(
      onTap: () {
        if (_selectedIdx == idx) return;
        setState(() {
          _selectedIdx = idx;
          _syncDefaultsForActive();
        });
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? palette.ink.withValues(alpha: 0.08) : palette.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? palette.ink : palette.hairline,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cand.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: palette.ink,
                    ),
                  ),
                  if (cand.detailHint.isNotEmpty)
                    Text(
                      cand.detailHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: palette.muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: cand.isCalibrated ? palette.amberSoftBg : palette.canvas,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: palette.hairline),
              ),
              child: Text(
                cand.sourceLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cand.isCalibrated ? palette.amberAccent : palette.sub,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
