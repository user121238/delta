import 'package:flutter/material.dart';
import '../../data/app_db.dart';
import '../../models/delta_models.dart';
import 'shared_widgets.dart';

/// Asks for explicit first-time outbound consent before sending data to [recipient].
/// Refusal or dismissal returns `false` and never sends a request.
///
/// Legacy bare `ai:<host>` scopes cannot distinguish data categories (e.g. ping
/// vs photos) and are never allowed to auto-approve a request.
Future<bool> ensureNetworkConsent(
  BuildContext context, {
  required AppDb db,
  required String scope,
  required String recipient,
  required String dataCategories,
  String? note,
}) async {
  final isBareAiHost = NetworkConsentScopes.isLegacyBareAiHostScope(scope);
  final effectiveScope =
      isBareAiHost ? '$scope:${dataCategories.trim()}' : scope;
  if (!isBareAiHost) {
    final existing = await db.getNetworkConsent(effectiveScope);
    if (existing == true) return true;
  }
  if (!context.mounted) return false;

  final approved = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final palette = DeltaPalette.of(ctx);
      return AlertDialog(
        title: const Text(
          '联网发送确认',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '接收方：$recipient',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.ink),
            ),
            const SizedBox(height: 8),
            Text(
              '发送内容：$dataCategories',
              style: TextStyle(fontSize: 13, height: 1.5, color: palette.sub),
            ),
            if (note != null && note.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                note.trim(),
                style: TextStyle(fontSize: 12.5, height: 1.45, color: palette.muted),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '本地记录、食物查询和基础统计无需联网。暂不发送后仍可正常手记。',
              style: TextStyle(fontSize: 12, height: 1.45, color: palette.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('暂不发送'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: palette.ink),
            child: Text('同意并发送', style: TextStyle(color: palette.onInk)),
          ),
        ],
      );
    },
  );

  if (approved == true) {
    await db.setNetworkConsent(effectiveScope, true);
    return true;
  }
  await db.setNetworkConsent(effectiveScope, false);
  return false;
}

/// Checks consent for the actual outbound AI endpoints and data categories.
/// For two-stage OCR (distinct vision model or >= 3 images), both the vision
/// OCR endpoint and the primary text endpoint must be explicitly authorized.
Future<bool> ensureAiNetworkConsent(
  BuildContext context, {
  required AppDb db,
  required AiConfig config,
  required int imageCount,
  required String textDataCategories,
  required String imageDataCategories,
  String visionDataCategories = '附加图片与辅助识别文字',
}) async {
  final hasImages = imageCount > 0;
  final vis = config.resolveRoute(true);
  final pri = config.resolveRoute(false);
  final hasDistinctPrimary =
      pri.apiKey.trim().isNotEmpty &&
      vis.model.trim().toLowerCase() != pri.model.trim().toLowerCase();
  final usesTwoStageOcr =
      hasImages &&
      vis.apiKey.trim().isNotEmpty &&
      (hasDistinctPrimary || imageCount >= 3);

  if (!usesTwoStageOcr) {
    final route = hasImages ? vis : pri;
    final scope = hasImages
        ? NetworkConsentScopes.aiImages(route.baseUrl)
        : NetworkConsentScopes.aiText(route.baseUrl);
    return ensureNetworkConsent(
      context,
      db: db,
      scope: scope,
      recipient: NetworkConsentScopes.hostOf(route.baseUrl),
      dataCategories: hasImages ? imageDataCategories : textDataCategories,
    );
  }

  final visionOk = await ensureNetworkConsent(
    context,
    db: db,
    scope: NetworkConsentScopes.aiVisionOcr(vis.baseUrl),
    recipient: '${NetworkConsentScopes.hostOf(vis.baseUrl)}（视觉识图）',
    dataCategories: visionDataCategories,
  );
  if (!visionOk || !context.mounted) return false;

  return ensureNetworkConsent(
    context,
    db: db,
    scope: NetworkConsentScopes.aiText(pri.baseUrl),
    recipient: '${NetworkConsentScopes.hostOf(pri.baseUrl)}（主模型解析）',
    dataCategories: '$textDataCategories及视觉识别文字',
  );
}
