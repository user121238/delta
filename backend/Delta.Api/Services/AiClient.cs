using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Delta.Api.Data;
using Delta.Api.Models;

namespace Delta.Api.Services;

public sealed partial class AiClient
{
    private readonly HttpClient _http;

    public AiClient(HttpClient http)
    {
        _http = http;
        _http.Timeout = TimeSpan.FromSeconds(90);
    }

    public sealed record ExtractedEntry(
        string OccurredDate,
        string Kind,
        string Summary,
        string AiComment,
        JsonElement Payload,
        List<int> MediaIndexes,
        string? OccurredTime = null,
        long? ReplaceEntryId = null,
        List<string>? MediaUrls = null);

    public sealed record AiParseResult(
        string Reply,
        List<ExtractedEntry> Entries,
        List<long> RestoreIds,
        List<long> DeleteIds);

    private const string SharedDomainRules = """
        【营养与单位校准铁律（必须严格遵守）】
        1. 体重单位统一为“斤”（1 公斤 = 2 斤）。绝不能把“0.3 斤”写成“0.3 公斤”；做减法（如 140.5 - 132 = 8.5 斤）必须算准。
        2. 常见食物热量参考锚点（禁止严重低估）：
           - 1 个水煮蛋 ≈ 70 kcal（蛋白 6g）
           - 200ml 纯牛奶 ≈ 120 kcal（蛋白 6.5g）
           - 1 根甜玉米 ≈ 140–160 kcal
           - 100g 熟米饭 ≈ 116 kcal；150g 熟米饭 ≈ 175 kcal
           - 1 个油炸鸡腿（琵琶腿）≈ 220–260 kcal
           - 食堂炒青菜/土豆丝（含明油）≈ 100–200 kcal
           - 1 杯纯黑咖啡 ≈ 2 kcal
        3. 回复风格：直接、务实、零废话。严禁出现“祝你有美好的一天”、“遵守交通规则”、“减脂是一个渐进的过程”等套话；结合用户当前摄入、运动和体重数据给具体结论与微调建议。
        """;

    private const string SharedEntrySchema = """
        【entries 数组元素结构（每条独立事件拆成一个对象；多张图对应多餐/多次运动时必须拆分，不能全塞进同一条）】
        {
          "replace_entry_id": null,
          "occurred_date": "YYYY-MM-DD",
          "occurred_time": "HH:mm",
          "kind": "meal | workout | weight | note",
          "summary": "简短标题，如：早餐 · 2鸡蛋+玉米+牛奶 / 早高峰通勤骑行 / 晨重 140.5 斤",
          "ai_comment": "针对这一条的简短点评（1句话）",
          "media_indexes": [0],
          "media_urls": [],
          "payload": { }
        }
        说明：
        - `replace_entry_id`（可选整数）：仅当用户明确要更正、替换或给 `[最近日志]` 中已有某条 `#id` 补绑图片时填写该 `#id`（将直接更新原记录而非制造重复条目！）。新增记录时省略或填 `null`。
        - `occurred_time` 为 24 小时制 `HH:mm`（可选）：仅当用户或图片明确提到具体发生时间点或早/中/晚时段（如“昨晚不到12点睡”填 `23:45`、“中午12点吃面”填 `12:00`、“早上7点半称重”填 `07:30`）时填写；未提及具体时间时省略或留空。
        - `media_indexes` 为本轮新上传图片编号数组（0 基，对应【图0】【图1】…）；不涉及新图填 `[]`。
        - `media_urls`（可选字符串数组）：仅当用户要求将之前对话里发过的图片（见历史消息 `[附带历史图片 ...: /uploads/...]`）补充绑定到记录时，填入对应的 `/uploads/...` 路径；平时留空 `[]`。

        【各 kind 的 payload 约定】
        - meal: { "meal_type": "breakfast|lunch|dinner|snack", "kcal": 410, "protein_g": 20, "carbs_g": 45, "fat_g": 12, "is_high_sodium": false, "items": [{"name":"食物名","amount":"分量","kcal":140}] }
          注意：若用户说明“两人份/双人份”，请在 items 和 kcal 中按单人份（÷2）估算并在 summary 注明。
        - workout: { "workout_type": "cycling|strength|running|other", "title": "运动标题", "duration_min": 61, "distance_km": 13.2, "avg_hr": 155, "elevation_m": 47.2, "active_kcal": 405, "sets": [{"move":"深蹲","sets":5,"reps":20}] }
        - weight: { "jin": 140.5, "kg": 70.25 }
        - note: { "tags": ["sleep"|"soreness"|"route"|"mood"], "sleep_hours": 6.5, "bedtime": "00:30" }
        """;

    public async Task<AiParseResult> ParseTimelineLogAsync(
        AiRuntimeConfig config,
        string snapshot,
        string defaultDate,
        string? rawText,
        List<string> imageDataUrls,
        CancellationToken ct = default)
    {
        var hasImages = imageDataUrls.Count > 0;
        var (effectiveText, sendImages) = await PrepareMultimodalInputAsync(config, rawText, imageDataUrls, ct);
        var (baseUrl, apiKey, model) = config.ResolveRoute(sendImages.Count > 0);

        if (string.IsNullOrWhiteSpace(apiKey))
        {
            throw new InvalidOperationException("未配置 AI API Key，请先在设置中填写（或改用“快捷手记”）。");
        }

        var systemPrompt = $$"""
            你是 Delta（个人减脂与生活时间线副驾驶）。
            当前本地日期：{{defaultDate}}。
            {{snapshot}}

            {{SharedDomainRules}}

            【任务】
            把用户的输入（及图片内容）拆解为 1~N 条时间线日志，并给出简练的一句话总评。
            如果用户提到“昨晚”“昨天”“今早”，请正确推算 occurred_date（YYYY-MM-DD）。

            【输出格式：必须严格输出合法 JSON 对象，禁止包裹多余解释】
            {
              "reply": "简练务实的一句话总评",
              "entries": [ ... ]
            }

            {{SharedEntrySchema}}
            """;

        var userText = string.IsNullOrWhiteSpace(effectiveText)
            ? "请识别图片内容并拆解为时间线日志。"
            : effectiveText;

        var messages = new List<object>
        {
            new { role = "system", content = systemPrompt },
            BuildUserMessage(userText, sendImages)
        };

        var rawResponse = await CallChatCompletionsAsync(baseUrl, apiKey, model, messages, wantJsonObject: sendImages.Count == 0, ct);
        return ParseJsonResponse(rawResponse, defaultDate, rawText, allowEmptyEntries: false);
    }

    public async Task<AiParseResult> ChatWithContextAsync(
        AiRuntimeConfig config,
        string snapshot,
        string defaultDate,
        List<ChatMessageDto> history,
        string? userMessage,
        List<string> imageDataUrls,
        CancellationToken ct = default)
    {
        var (effectiveText, sendImages) = await PrepareMultimodalInputAsync(config, userMessage, imageDataUrls, ct);
        var (baseUrl, apiKey, model) = config.ResolveRoute(sendImages.Count > 0);

        if (string.IsNullOrWhiteSpace(apiKey))
        {
            throw new InvalidOperationException("未配置 AI API Key，请先在右上角设置中填写。");
        }

        var systemPrompt = $$"""
            你是 Delta（个人减脂与生活时间线副驾驶）。
            当前本地日期：{{defaultDate}}。
            {{snapshot}}

            {{SharedDomainRules}}

            【职责】
            1. 结合动态状态快照，用简洁、直接的风格回答用户的饮食、运动、路线、作息或复盘问题。
            2. **结构化动作铁律（禁止只口头承诺）**：
               - 只要用户在本轮上传了新图片，或提到了任何饮食/运动/体重/睡眠记录，**必须**同步放进 `entries` 生成草稿（禁止只回复不填 `entries`）。
               - 若用户是在更正某条误记、补绑刚发过的历史图片，或说“搞错了，这才是…”：优先用 `replace_entry_id` 原位更新对应 `#id`（补绑历史图片请从历史 `[附带历史图片 ...: /uploads/...]` 原样复制路径到 `media_urls`），并可将彻底作废的旧记录 `#id` 放进 `delete_ids` 软删进回收站，绝不反复堆砌重复条！
            3. **误删恢复能力**：如果用户要求恢复误删的记录：
               - 若 `[回收站（近期误删可恢复）]` 里有对应 `#id`，把这些数字 `id` 放进 `"restore_ids": [5]`（不要在 `entries` 里重复新建）。
               - 若回收站里没有、但历史对话里能找到原始描述，则按原日期和内容重新在 `entries` 里生成一条记录恢复。
            4. 如果用户只是单纯提问或闲聊、没有汇报任何新记录/更正/删改/恢复请求，`entries`、`restore_ids`、`delete_ids` 返回空数组 `[]`。

            【输出格式：必须严格输出合法 JSON 对象】
            {
              "reply": "给用户的 Markdown 回复内容（禁止客套废话）",
              "entries": [ ... ],
              "restore_ids": [],
              "delete_ids": []
            }

            {{SharedEntrySchema}}
            """;

        var apiMessages = new List<object>
        {
            new { role = "system", content = systemPrompt }
        };

        foreach (var h in history.TakeLast(12))
        {
            var msgText = h.MediaUrls.Count > 0
                ? $"{h.Content}\n[附带历史图片 {h.MediaUrls.Count} 张: {string.Join(", ", h.MediaUrls)}]"
                : h.Content;
            apiMessages.Add(new { role = h.Role == "assistant" ? "assistant" : "user", content = msgText });
        }

        var finalUserText = string.IsNullOrWhiteSpace(effectiveText) ? "请看图分析并记录。" : effectiveText;
        apiMessages.Add(BuildUserMessage(finalUserText, sendImages));

        var rawResponse = await CallChatCompletionsAsync(baseUrl, apiKey, model, apiMessages, wantJsonObject: sendImages.Count == 0, ct);
        return ParseJsonResponse(rawResponse, defaultDate, userMessage, allowEmptyEntries: true);
    }

    public async Task<ExtractedEntry> RecalculateEntryAsync(
        AiRuntimeConfig config,
        string snapshot,
        EntryDto existing,
        string? rawTextOverride,
        string? hint,
        List<string> imageDataUrls,
        CancellationToken ct = default)
    {
        var effectiveInput = $$"""
            【待重算记录】
            - 日期: {{existing.OccurredDate}}
            - 类型: {{existing.Kind}}
            - 当前标题: {{existing.Summary}}
            - 原始描述: {{(rawTextOverride ?? existing.RawText)}}
            - 当前指标: {{existing.Payload.GetRawText()}}
            - 用户修正/重算要求: {{(string.IsNullOrWhiteSpace(hint) ? "请重新核对图片与食材分量，给出更准确的卡路里、蛋白质和明细。" : hint)}}
            """;

        var (effectiveText, sendImages) = await PrepareMultimodalInputAsync(config, effectiveInput, imageDataUrls, ct);
        var (baseUrl, apiKey, model) = config.ResolveRoute(sendImages.Count > 0);

        if (string.IsNullOrWhiteSpace(apiKey))
        {
            throw new InvalidOperationException("未配置 AI API Key，请先在设置中填写。");
        }

        var systemPrompt = $$"""
            你是 Delta（个人减脂与生活时间线副驾驶）。
            当前本地日期：{{existing.OccurredDate}}。
            {{snapshot}}

            {{SharedDomainRules}}

            【任务】
            根据用户的修正要求（以及原图/原文），**重新计算这一条记录**的 `summary`、`payload`（包括明细 `items` 与总热量 `kcal`）和 `ai_comment`。
            只输出 1 条更新后的条目放入 `entries` 数组。

            【输出格式：严格输出合法 JSON 对象】
            {
              "reply": "一句话说明重算结果",
              "entries": [ ... ]
            }

            {{SharedEntrySchema}}
            """;

        var messages = new List<object>
        {
            new { role = "system", content = systemPrompt },
            BuildUserMessage(effectiveText, sendImages)
        };

        var rawResponse = await CallChatCompletionsAsync(baseUrl, apiKey, model, messages, wantJsonObject: sendImages.Count == 0, ct);
        var parsed = ParseJsonResponse(rawResponse, existing.OccurredDate, rawTextOverride ?? existing.RawText, allowEmptyEntries: false);
        return parsed.Entries[0];
    }

    /// <summary>
    /// If images are present AND a dedicated vision model differs from the primary text model,
    /// run a focused visual extraction pass first, then pass the extracted facts + user text to the stronger text model.
    /// </summary>
    private async Task<(string EffectiveText, List<string> RemainingImages)> PrepareMultimodalInputAsync(
        AiRuntimeConfig config,
        string? userText,
        List<string> imageDataUrls,
        CancellationToken ct)
    {
        if (imageDataUrls.Count == 0)
        {
            return (userText ?? "", []);
        }

        var (visUrl, visKey, visModel) = config.ResolveRoute(hasImages: true);
        var (priUrl, priKey, priModel) = config.ResolveRoute(hasImages: false);

        var hasDistinctPrimary = !string.IsNullOrWhiteSpace(priKey) &&
                                 !string.Equals(visModel, priModel, StringComparison.OrdinalIgnoreCase);

        // Single-shot for 1-2 images when text and vision share one multimodal model;
        // for >=3 images or distinct vision/text models, split per-image OCR first so synthesis gets clean text + JSON mode.
        var useTwoStageOcr = !string.IsNullOrWhiteSpace(visKey) && (hasDistinctPrimary || imageDataUrls.Count >= 3);

        if (!useTwoStageOcr)
        {
            var imgHeader = $"本次共附带 {imageDataUrls.Count} 张图片（按顺序编号为 图0 ~ 图{imageDataUrls.Count - 1}），请按各自所属事件拆分 entries 并填写对应的 media_indexes。";
            var combinedPrompt = string.IsNullOrWhiteSpace(userText) ? imgHeader : $"{imgHeader}\n{userText}";
            return (combinedPrompt, imageDataUrls);
        }

        var ocrPrompt = """
            请客观描述这张图片内容（不要输出JSON，不要做减肥建议）：
            - 若是餐食照片：逐一列出看到的食物名称、烹饪方式（如油炸/清蒸/炒）及大致份量。
            - 若是运动手表/App截图（如小米运动健康）：精确抄录图上显示的所有指标数字，明确标注单位并区分开“平均速度(km/h)”与“平均心率(BPM)”（运动类型、距离km、时长、均速km/h、活动消耗kcal、平均心率BPM、最大心率BPM、累计上升/下降米数、日期时间）。
            - 若是体重秤截图：精确抄录数字和单位。
            """;

        // Run per-image OCR with bounded concurrency (2) so multi-image inputs never cross-contaminate
        // and never exceed per-request image count limits on free vision models.
        using var gate = new SemaphoreSlim(2);
        var results = new string[imageDataUrls.Count];
        var tasks = imageDataUrls.Select(async (dataUrl, idx) =>
        {
            await gate.WaitAsync(ct);
            try
            {
                var visionMessages = new List<object>
                {
                    new { role = "system", content = ocrPrompt },
                    BuildUserMessage(
                        string.IsNullOrWhiteSpace(userText)
                            ? $"这是【图{idx}】，请提取图中食物或运动数字指标："
                            : $"这是【图{idx}】（用户整体附言：{userText}），请提取这张图中的客观信息：",
                        [dataUrl])
                };
                var text = await CallChatCompletionsAsync(visUrl, visKey, visModel, visionMessages, wantJsonObject: false, ct);
                results[idx] = $"【图{idx} 识别结果】\n{text.Trim()}";
            }
            finally
            {
                gate.Release();
            }
        });
        await Task.WhenAll(tasks);

        var combined = $"""
            本次共上传 {imageDataUrls.Count} 张图片（编号 0 ~ {imageDataUrls.Count - 1}）。请根据每张图的内容拆分 entries，并为每条填写对应的 `media_indexes`（例如某餐只对应图0填 [0]，某次运动对应图2填 [2]）。
            {(string.IsNullOrWhiteSpace(userText) ? "" : $"用户原话：{userText}\n")}
            [视觉模型({visModel})逐图识别结果]
            {string.Join("\n\n", results)}
            """.Trim();

        return (combined, []);
    }

    private async Task<string> CallChatCompletionsAsync(
        string baseUrl,
        string apiKey,
        string model,
        List<object> messages,
        bool wantJsonObject,
        CancellationToken ct)
    {
        var endpoint = baseUrl.TrimEnd('/');
        if (!endpoint.EndsWith("/chat/completions", StringComparison.OrdinalIgnoreCase))
        {
            endpoint += "/chat/completions";
        }

        var body = new Dictionary<string, object?>
        {
            ["model"] = model,
            ["messages"] = messages,
            ["temperature"] = 0.2
        };
        if (wantJsonObject)
        {
            body["response_format"] = new { type = "json_object" };
        }

        var contentStr = await SendRequestAsync(endpoint, apiKey, body, ct);

        if (contentStr.ErrorStatus == 400 && wantJsonObject)
        {
            body.Remove("response_format");
            contentStr = await SendRequestAsync(endpoint, apiKey, body, ct);
        }

        if (contentStr.ErrorStatus is not null)
        {
            throw new HttpRequestException($"AI 接口调用失败 ({contentStr.ErrorStatus}): {contentStr.Body}");
        }

        using var doc = JsonDocument.Parse(contentStr.Body);
        var root = doc.RootElement;
        if (!root.TryGetProperty("choices", out var choices) || choices.GetArrayLength() == 0)
        {
            throw new InvalidOperationException($"AI 返回格式异常: {contentStr.Body}");
        }

        var msgEl = choices[0].GetProperty("message");
        if (msgEl.TryGetProperty("content", out var textEl) && textEl.ValueKind == JsonValueKind.String)
        {
            return textEl.GetString() ?? "";
        }

        return "";
    }

    private async Task<(int? ErrorStatus, string Body)> SendRequestAsync(
        string endpoint,
        string apiKey,
        Dictionary<string, object?> body,
        CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Post, endpoint);
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        req.Content = new StringContent(JsonSerializer.Serialize(body, DeltaDb.JsonOpts), Encoding.UTF8, "application/json");

        using var resp = await _http.SendAsync(req, ct);
        var respBody = await resp.Content.ReadAsStringAsync(ct);
        if (!resp.IsSuccessStatusCode)
        {
            return ((int)resp.StatusCode, respBody);
        }
        return (null, respBody);
    }

    private static object BuildUserMessage(string text, List<string> imageDataUrls)
    {
        if (imageDataUrls.Count == 0)
        {
            return new { role = "user", content = text };
        }

        var parts = new List<object>
        {
            new { type = "text", text }
        };
        for (var i = 0; i < imageDataUrls.Count; i++)
        {
            if (imageDataUrls.Count > 1)
            {
                parts.Add(new { type = "text", text = $"【图{i}】" });
            }
            parts.Add(new
            {
                type = "image_url",
                image_url = new { url = imageDataUrls[i] }
            });
        }
        return new { role = "user", content = parts };
    }

    private static AiParseResult ParseJsonResponse(
        string raw,
        string defaultDate,
        string? fallbackText,
        bool allowEmptyEntries)
    {
        var cleaned = StripCodeFence(raw);
        var jsonSlice = ExtractOuterJsonObject(cleaned);

        if (jsonSlice is not null)
        {
            try
            {
                using var doc = JsonDocument.Parse(jsonSlice);
                var root = doc.RootElement;
                var reply = root.TryGetProperty("reply", out var rEl) && rEl.ValueKind == JsonValueKind.String
                    ? rEl.GetString() ?? ""
                    : cleaned;

                var list = new List<ExtractedEntry>();
                if (root.TryGetProperty("entries", out var entriesEl) && entriesEl.ValueKind == JsonValueKind.Array)
                {
                    foreach (var item in entriesEl.EnumerateArray())
                    {
                        if (item.ValueKind != JsonValueKind.Object) continue;

                        var hasKind = item.TryGetProperty("kind", out var kEl) && kEl.ValueKind == JsonValueKind.String;
                        var kind = hasKind ? kEl.GetString() ?? "" : "";
                        var hasPayload = item.TryGetProperty("payload", out var pEl) && pEl.ValueKind == JsonValueKind.Object;
                        var summary = item.TryGetProperty("summary", out var sEl) && sEl.ValueKind == JsonValueKind.String
                            ? sEl.GetString() ?? ""
                            : "";

                        // Ignore malformed/empty objects emitted in chat mode
                        if (allowEmptyEntries && !EntryKinds.All.Contains(kind) && string.IsNullOrWhiteSpace(summary) && !hasPayload)
                        {
                            continue;
                        }

                        if (!EntryKinds.All.Contains(kind)) kind = EntryKinds.Note;

                        var date = item.TryGetProperty("occurred_date", out var dEl) && DateOnly.TryParse(dEl.GetString(), out _)
                            ? dEl.GetString()!
                            : defaultDate;

                        string? occurredTime = null;
                        if (item.TryGetProperty("occurred_time", out var tEl) && tEl.ValueKind == JsonValueKind.String)
                        {
                            var rawTime = tEl.GetString()?.Trim();
                            if (!string.IsNullOrWhiteSpace(rawTime) && TimeOnly.TryParseExact(
                                rawTime,
                                ["HH:mm", "H:mm", "HH:mm:ss"],
                                CultureInfo.InvariantCulture,
                                DateTimeStyles.None,
                                out var parsedTime))
                            {
                                occurredTime = parsedTime.ToString("HH:mm:ss", CultureInfo.InvariantCulture);
                            }
                        }

                        var comment = item.TryGetProperty("ai_comment", out var cEl) && cEl.ValueKind == JsonValueKind.String
                            ? cEl.GetString() ?? ""
                            : "";
                        var payload = hasPayload
                            ? pEl.Clone()
                            : JsonDocument.Parse("{}").RootElement.Clone();

                        var mediaIndexes = new List<int>();
                        if (item.TryGetProperty("media_indexes", out var mEl) && mEl.ValueKind == JsonValueKind.Array)
                        {
                            foreach (var idxEl in mEl.EnumerateArray())
                            {
                                if (idxEl.ValueKind == JsonValueKind.Number && idxEl.TryGetInt32(out var idx) && idx >= 0)
                                {
                                    mediaIndexes.Add(idx);
                                }
                            }
                        }

                        long? replaceEntryId = null;
                        if (item.TryGetProperty("replace_entry_id", out var repEl)
                            && repEl.ValueKind == JsonValueKind.Number
                            && repEl.TryGetInt64(out var repId)
                            && repId > 0)
                        {
                            replaceEntryId = repId;
                        }

                        var mediaUrls = new List<string>();
                        if (item.TryGetProperty("media_urls", out var muEl) && muEl.ValueKind == JsonValueKind.Array)
                        {
                            foreach (var uEl in muEl.EnumerateArray())
                            {
                                if (uEl.ValueKind == JsonValueKind.String)
                                {
                                    var u = uEl.GetString()?.Trim();
                                    if (!string.IsNullOrWhiteSpace(u)) mediaUrls.Add(u);
                                }
                            }
                        }

                        if (string.IsNullOrWhiteSpace(summary))
                        {
                            summary = kind switch
                            {
                                EntryKinds.Meal => "饮食记录",
                                EntryKinds.Workout => "运动记录",
                                EntryKinds.Weight => "体重记录",
                                _ => TruncateSummary(fallbackText, "随手记")
                            };
                        }

                        list.Add(new ExtractedEntry(
                            date,
                            kind,
                            summary,
                            comment,
                            payload,
                            mediaIndexes,
                            occurredTime,
                            replaceEntryId,
                            mediaUrls));
                    }
                }

                var restoreIds = new List<long>();
                if (root.TryGetProperty("restore_ids", out var resEl) && resEl.ValueKind == JsonValueKind.Array)
                {
                    foreach (var rIdEl in resEl.EnumerateArray())
                    {
                        if (rIdEl.ValueKind == JsonValueKind.Number && rIdEl.TryGetInt64(out var rId) && rId > 0)
                        {
                            restoreIds.Add(rId);
                        }
                    }
                }

                var deleteIds = new List<long>();
                if (root.TryGetProperty("delete_ids", out var delEl) && delEl.ValueKind == JsonValueKind.Array)
                {
                    foreach (var dIdEl in delEl.EnumerateArray())
                    {
                        if (dIdEl.ValueKind == JsonValueKind.Number && dIdEl.TryGetInt64(out var dId) && dId > 0)
                        {
                            deleteIds.Add(dId);
                        }
                    }
                }

                if (list.Count == 0 && restoreIds.Count == 0 && deleteIds.Count == 0 && !allowEmptyEntries)
                {
                    list.Add(new ExtractedEntry(
                        defaultDate,
                        EntryKinds.Note,
                        TruncateSummary(fallbackText, "随手记"),
                        reply,
                        JsonDocument.Parse("{}").RootElement.Clone(),
                        []));
                }

                return new AiParseResult(reply, list, restoreIds, deleteIds);
            }
            catch (JsonException)
            {
                // Fall through to plain-text fallback
            }
        }

        var fallbackEntries = allowEmptyEntries
            ? []
            : new List<ExtractedEntry>
            {
                new(
                    defaultDate,
                    EntryKinds.Note,
                    TruncateSummary(fallbackText, "随手记"),
                    cleaned,
                    JsonDocument.Parse("{}").RootElement.Clone(),
                    [])
            };

        return new AiParseResult(cleaned, fallbackEntries, [], []);
    }

    private static string StripCodeFence(string text)
    {
        var trimmed = text.Trim();
        var match = CodeFenceRegex().Match(trimmed);
        return match.Success ? match.Groups[1].Value.Trim() : trimmed;
    }

    private static string? ExtractOuterJsonObject(string text)
    {
        var start = text.IndexOf('{');
        var end = text.LastIndexOf('}');
        if (start >= 0 && end > start)
        {
            return text[start..(end + 1)];
        }
        return null;
    }

    private static string TruncateSummary(string? text, string fallback)
    {
        if (string.IsNullOrWhiteSpace(text)) return fallback;
        var clean = text.ReplaceLineEndings(" ").Trim();
        return clean.Length <= 24 ? clean : clean[..24] + "…";
    }

    [GeneratedRegex(@"^```(?:json)?\s*([\s\S]*?)\s*```$", RegexOptions.IgnoreCase)]
    private static partial Regex CodeFenceRegex();
}
