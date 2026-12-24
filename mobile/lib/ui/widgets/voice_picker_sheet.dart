import 'package:flutter/material.dart';
import '../../models/voice_persona.dart';
import 'shared_widgets.dart';

/// Shared bottom sheet for switching Delta's humanized speaking style.
Future<VoiceStyle?> showVoiceStylePickerSheet(
  BuildContext context, {
  required VoiceStyle current,
}) {
  return showDeltaBottomSheet<VoiceStyle>(
    context: context,
    isScrollControlled: false,
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
    builder: (ctx) {
      final palette = DeltaPalette.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '挑选说话风格',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '完整版与轻量版全局同步——伴言、微点评、周复盘与 AI 回复语气都会跟着变',
            style: TextStyle(fontSize: 12, color: palette.sub, height: 1.45),
          ),
          const SizedBox(height: 12),
          for (final style in VoiceStyle.values)
            InkWell(
              onTap: () => Navigator.pop(ctx, style),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: current == style
                            ? palette.amberAccent
                            : palette.hairline,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            style.label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: current == style
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            style.tagline,
                            style: TextStyle(fontSize: 12, color: palette.sub),
                          ),
                        ],
                      ),
                    ),
                    if (current == style)
                      Icon(
                        Icons.check_rounded,
                        size: 19,
                        color: palette.amberAccent,
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
