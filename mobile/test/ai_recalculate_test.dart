import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';

void main() {
  final sampleEditedEntry = EntryItem(
    id: 42,
    occurredDate: '2026-12-22',
    occurredAt: '2026-12-22T12:15:00',
    kind: EntryKinds.meal,
    rawText: '食堂午餐，这是卤鸡腿不是红烧肉',
    mediaUrls: const ['/uploads/meal_1.jpg'],
    summary: '午餐 · 卤鸡腿米饭',
    payload: const {
      'kcal': 580,
      'protein_g': 22.0,
      'carbs_g': 60.0,
      'fat_g': 26.0,
      'items': [
        {'name': '卤鸡腿', 'amount': '1个', 'kcal': 240},
        {'name': '米饭', 'amount': '1碗', 'kcal': 230},
      ],
    },
    aiComment: '旧点评',
    status: EntryStatuses.confirmed,
    createdAt: '2026-12-22T12:15:00',
  );

  const edits = [
    '标题摘要: 「午餐 · 红烧肉米饭」→「午餐 · 卤鸡腿米饭」',
    '食物明细: [红烧肉(350kcal)、米饭(230kcal)] → [卤鸡腿 1个(240kcal)、米饭 1碗(230kcal)]',
  ];

  test('recalculateEntry prioritizes userEdits over image in single-stage mode', () async {
    Map<String, dynamic>? capturedBody;
    final mockClient = MockClient((req) async {
      capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'reply': '已按卤鸡腿重算',
                  'entries': [
                    {
                      'occurred_date': '2026-12-22',
                      'kind': 'meal',
                      'summary': '午餐 · 卤鸡腿米饭',
                      'ai_comment': '按卤鸡腿重新估算',
                      'payload': {
                        'kcal': 470,
                        'protein_g': 28.0,
                        'carbs_g': 56.0,
                        'fat_g': 14.0,
                        'items': [
                          {'name': '卤鸡腿', 'amount': '1个', 'kcal': 240},
                          {'name': '米饭', 'amount': '1碗', 'kcal': 230},
                        ],
                      },
                    },
                  ],
                }),
              },
            },
          ],
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    const config = AiConfig(
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'test-key',
      model: 'gpt-4o-mini',
    );

    final result = await AiClient.recalculateEntry(
      config: config,
      snapshot: '[食物校准库]',
      existing: sampleEditedEntry,
      rawTextOverride: sampleEditedEntry.rawText,
      userEdits: edits,
      imageDataUrls: const ['data:image/jpeg;base64,AAAA'],
      client: mockClient,
    );

    expect(result.summary, '午餐 · 卤鸡腿米饭');
    expect(result.payload['kcal'], 470);
    final messages = capturedBody!['messages'] as List;
    final sysContent = (messages[0] as Map)['content'] as String;
    final userParts = (messages[1] as Map)['content'] as List;
    final userText = (userParts[0] as Map)['text'] as String;

    expect(sysContent, contains('纠错优先级铁律'));
    expect(userText, contains('仅作辅助核对'));
    expect(userText, contains('本次手动修正项'));
    expect(userText, contains('卤鸡腿'));
    expect(userText, contains('严禁退回旧识别结果'));
    expect(userText, isNot(contains('请重新核对图片与食材分量')));
  });

  test('recalculateEntry marks two-stage OCR as subordinate when correcting', () async {
    final calls = <Map<String, dynamic>>[];
    final mockClient = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      calls.add(body);
      final isVisionCall = body['model'] == 'vision-model';
      final content = isVisionCall
          ? '图中像是红烧肉和米饭'
          : jsonEncode({
              'reply': '已按卤鸡腿重算',
              'entries': [
                {
                  'occurred_date': '2026-12-22',
                  'kind': 'meal',
                  'summary': '午餐 · 卤鸡腿米饭',
                  'ai_comment': '按卤鸡腿估算',
                  'payload': {'kcal': 470, 'protein_g': 28.0},
                },
              ],
            });
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    const config = AiConfig(
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'primary-key',
      model: 'text-model',
      visionBaseUrl: 'https://vision.example.com/v1',
      visionApiKey: 'vision-key',
      visionModel: 'vision-model',
    );

    final result = await AiClient.recalculateEntry(
      config: config,
      snapshot: '[状态]',
      existing: sampleEditedEntry,
      rawTextOverride: sampleEditedEntry.rawText,
      userEdits: edits,
      imageDataUrls: const ['data:image/jpeg;base64,BBBB'],
      client: mockClient,
    );

    expect(calls.length, 2);
    expect(calls[0]['model'], 'vision-model');
    expect(calls[1]['model'], 'text-model');
    expect(result.summary, '午餐 · 卤鸡腿米饭');

    final primaryUserMsg = ((calls[1]['messages'] as List)[1] as Map)['content'] as String;
    final editsIdx = primaryUserMsg.indexOf('本次手动修正项');
    final ocrIdx = primaryUserMsg.indexOf('原图辅助 OCR');
    expect(editsIdx, greaterThanOrEqualTo(0));
    expect(ocrIdx, greaterThan(editsIdx));
    expect(primaryUserMsg, contains('可能存在误识别'));
  });

  test('recalculateEntry skips vision OCR when imageDataUrls is empty', () async {
    final calls = <Map<String, dynamic>>[];
    final mockClient = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      calls.add(body);
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'reply': 'ok',
                  'entries': [
                    {
                      'occurred_date': '2026-12-22',
                      'kind': 'meal',
                      'summary': '午餐 · 卤鸡腿米饭',
                      'ai_comment': '纯文字重算',
                      'payload': {'kcal': 460},
                    },
                  ],
                }),
              },
            },
          ],
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    const config = AiConfig(
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'primary-key',
      model: 'text-model',
      visionBaseUrl: 'https://vision.example.com/v1',
      visionApiKey: 'vision-key',
      visionModel: 'vision-model',
    );

    final result = await AiClient.recalculateEntry(
      config: config,
      snapshot: '[状态]',
      existing: sampleEditedEntry,
      userEdits: edits,
      imageDataUrls: const [],
      client: mockClient,
    );

    expect(calls.length, 1);
    expect(calls[0]['model'], 'text-model');
    expect(result.payload['kcal'], 460);
  });

  test('recalculateEntry decodes UTF-8 without charset header and rejects invalid JSON', () async {
    const config = AiConfig(
      baseUrl: 'https://api.example.com/v1',
      apiKey: 'primary-key',
      model: 'text-model',
    );

    final utf8Client = MockClient((_) async {
      final raw = jsonEncode({
        'choices': [
          {
            'message': {
              'content': jsonEncode({
                'reply': '已按中文更新',
                'entries': [
                  {
                    'occurred_date': '2026-12-22',
                    'kind': 'meal',
                    'summary': '午餐 · 鸡腿米饭',
                    'ai_comment': '蛋白质充足',
                    'payload': {'kcal': 480, 'protein_g': 32},
                  }
                ],
              }),
            },
          }
        ],
      });
      // Omit charset in content-type header to reproduce latin1 mojibake bug.
      return http.Response.bytes(
        utf8.encode(raw),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final ok = await AiClient.recalculateEntry(
      config: config,
      snapshot: '[状态]',
      existing: sampleEditedEntry,
      userEdits: const [],
      imageDataUrls: const [],
      client: utf8Client,
    );
    expect(ok.summary, '午餐 · 鸡腿米饭');
    expect(ok.aiComment, '蛋白质充足');

    final badJsonClient = MockClient((_) async => http.Response.bytes(
          utf8.encode(jsonEncode({
            'choices': [
              {
                'message': {'content': '抱歉，我无法识别这张图片。'}
              }
            ]
          })),
          200,
          headers: {'content-type': 'application/json'},
        ));
    expect(
      () => AiClient.recalculateEntry(
        config: config,
        snapshot: '[状态]',
        existing: sampleEditedEntry,
        userEdits: const [],
        imageDataUrls: const [],
        client: badJsonClient,
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
