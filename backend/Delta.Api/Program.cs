using System.Text.Json;
using System.Text.RegularExpressions;
using Delta.Api.Data;
using Delta.Api.Models;
using Delta.Api.Services;
using Microsoft.Extensions.FileProviders;

LoadDotEnvIfPresent();

var builder = WebApplication.CreateBuilder(args);

builder.Services.ConfigureHttpJsonOptions(opts =>
{
    opts.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
});

builder.Services.AddHttpClient<AiClient>();

var dataDir = Environment.GetEnvironmentVariable("DELTA_DATA_DIR");
if (string.IsNullOrWhiteSpace(dataDir))
{
    dataDir = Path.Combine(builder.Environment.ContentRootPath, "data");
}

var db = new DeltaDb(dataDir);
db.Initialize();

var mediaStore = new MediaStore(dataDir);
builder.Services.AddSingleton(db);
builder.Services.AddSingleton(mediaStore);

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles(new StaticFileOptions
{
    OnPrepareResponse = ctx =>
    {
        if (ctx.File.Name.Equals("index.html", StringComparison.OrdinalIgnoreCase))
        {
            ctx.Context.Response.Headers.CacheControl = "no-store, no-cache, must-revalidate";
        }
    }
});
app.UseStaticFiles(new StaticFileOptions
{
    FileProvider = new PhysicalFileProvider(mediaStore.UploadsRoot),
    RequestPath = "/uploads"
});

var api = app.MapGroup("/api");

api.MapGet("/health", () => Results.Ok(new
{
    ok = true,
    now = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")
}));

api.MapGet("/entries", async (DeltaDb database, string? kind, string? from, string? to, int? limit, CancellationToken ct) =>
{
    var entries = await database.GetEntriesAsync(kind, from, to, limit ?? 500, ct);
    return Results.Ok(entries);
});

api.MapPost("/logs", async (
    CreateLogRequest req,
    DeltaDb database,
    MediaStore media,
    AiClient ai,
    IConfiguration config,
    CancellationToken ct) =>
{
    var rawText = (req.RawText ?? "").Trim();
    var hasMedia = req.MediaDataUrls is { Count: > 0 };
    if (string.IsNullOrWhiteSpace(rawText) && !hasMedia && req.ManualPayload is null)
    {
        return Results.BadRequest(new { error = "请输入内容或上传图片。" });
    }

    var today = DateTime.Now.ToString("yyyy-MM-dd");
    var occurredDate = !string.IsNullOrWhiteSpace(req.OccurredDate) && DateOnly.TryParse(req.OccurredDate, out _)
        ? req.OccurredDate
        : today;
    var occurredAt = $"{occurredDate}T{DateTime.Now:HH:mm:ss}";

    var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);

    if (!req.UseAi)
    {
        var guessedKind = GuessSimpleKind(rawText, out var guessedPayload);
        var kind = !string.IsNullOrWhiteSpace(req.ManualKind) && EntryKinds.All.Contains(req.ManualKind)
            ? req.ManualKind
            : guessedKind;

        var payload = req.ManualPayload ?? guessedPayload;
        var summary = !string.IsNullOrWhiteSpace(req.ManualSummary)
            ? req.ManualSummary.Trim()
            : BuildManualSummary(kind, rawText, payload);

        var inserted = await database.InsertEntryAsync(
            occurredDate, occurredAt, kind, rawText, mediaUrls, summary, payload, "", EntryStatuses.Confirmed, ct);

        return Results.Ok(new CreateLogResponse("已直接保存到时间线。", [inserted], AiUsed: false));
    }

    var aiConfig = await database.GetAiConfigAsync(config, ct);
    var (_, routeKey, _) = aiConfig.ResolveRoute(hasMedia);
    if (string.IsNullOrWhiteSpace(routeKey))
    {
        var kind = GuessSimpleKind(rawText, out var guessedPayload);
        var summary = BuildManualSummary(kind, rawText, guessedPayload);
        var inserted = await database.InsertEntryAsync(
            occurredDate, occurredAt, kind, rawText, mediaUrls, summary, guessedPayload,
            "未配置 AI API Key，已按手记保存。", EntryStatuses.Confirmed, ct);

        return Results.Ok(new CreateLogResponse(
            "当前未配置 AI API Key，已直接按手记保存（点右上角设置可接入 DeepSeek / 智谱）。",
            [inserted],
            AiUsed: false,
            Warning: "NO_AI_KEY"));
    }

    try
    {
        var snapshot = await database.BuildDynamicContextSnapshotAsync(today, ct);
        var parsed = await ai.ParseTimelineLogAsync(
            aiConfig,
            snapshot,
            occurredDate,
            rawText,
            req.MediaDataUrls ?? [],
            ct);

        var created = await InsertParsedEntriesAsync(
            database, parsed.Entries, rawText, mediaUrls, ct);

        return Results.Ok(new CreateLogResponse(parsed.Reply, created, AiUsed: true));
    }
    catch (Exception ex)
    {
        return Results.Json(new { error = ex.Message }, statusCode: StatusCodes.Status502BadGateway);
    }
});

api.MapPatch("/entries/{id:long}", async (long id, UpdateEntryRequest req, DeltaDb database, CancellationToken ct) =>
{
    var updated = await database.UpdateEntryAsync(id, req, ct);
    return updated is null ? Results.NotFound(new { error = "记录不存在" }) : Results.Ok(updated);
});

api.MapPost("/entries/{id:long}/halve", async (long id, DeltaDb database, CancellationToken ct) =>
{
    var updated = await database.ToggleHalveMealAsync(id, ct);
    return updated is null ? Results.NotFound(new { error = "饮食记录不存在" }) : Results.Ok(updated);
});

api.MapPost("/entries/{id:long}/recalculate", async (
    long id,
    RecalculateEntryRequest? req,
    DeltaDb database,
    MediaStore media,
    AiClient ai,
    IConfiguration config,
    CancellationToken ct) =>
{
    var existing = await database.GetEntryByIdAsync(id, ct: ct);
    if (existing is null) return Results.NotFound(new { error = "记录不存在" });

    var aiConfig = await database.GetAiConfigAsync(config, ct);
    var imageDataUrls = await media.LoadAsDataUrlsAsync(existing.MediaUrls, ct);
    var (_, routeKey, _) = aiConfig.ResolveRoute(imageDataUrls.Count > 0);
    if (string.IsNullOrWhiteSpace(routeKey))
    {
        return Results.BadRequest(new { error = "未配置 AI API Key，请先在设置中填写。" });
    }

    try
    {
        var today = DateTime.Now.ToString("yyyy-MM-dd");
        var snapshot = await database.BuildDynamicContextSnapshotAsync(today, ct);
        var recalculated = await ai.RecalculateEntryAsync(
            aiConfig,
            snapshot,
            existing,
            req?.RawText,
            req?.Hint,
            imageDataUrls,
            ct);

        var nextRawText = !string.IsNullOrWhiteSpace(req?.RawText)
            ? req.RawText.Trim()
            : !string.IsNullOrWhiteSpace(req?.Hint) && !existing.RawText.Contains(req.Hint.Trim(), StringComparison.Ordinal)
                ? string.IsNullOrWhiteSpace(existing.RawText)
                    ? req.Hint.Trim()
                    : $"{existing.RawText}\n[补充修正] {req.Hint.Trim()}"
                : existing.RawText;

        var updated = await database.UpdateEntryAsync(
            id,
            new UpdateEntryRequest(
                Kind: existing.Kind,
                RawText: nextRawText,
                Summary: recalculated.Summary,
                Payload: recalculated.Payload,
                AiComment: recalculated.AiComment,
                Status: existing.Status),
            ct);

        return Results.Ok(updated);
    }
    catch (Exception ex)
    {
        return Results.Json(new { error = ex.Message }, statusCode: StatusCodes.Status502BadGateway);
    }
});

api.MapDelete("/entries/{id:long}", async (long id, DeltaDb database, CancellationToken ct) =>
{
    var deleted = await database.DeleteEntryAsync(id, ct);
    return deleted ? Results.Ok(new { ok = true }) : Results.NotFound(new { error = "记录不存在" });
});

api.MapGet("/entries/trash", async (DeltaDb database, int? limit, CancellationToken ct) =>
{
    var items = await database.GetDeletedEntriesAsync(limit ?? 30, ct);
    return Results.Ok(items);
});

api.MapPost("/entries/{id:long}/restore", async (long id, DeltaDb database, CancellationToken ct) =>
{
    var restored = await database.RestoreEntryAsync(id, ct);
    return restored is null ? Results.NotFound(new { error = "回收站中未找到该记录" }) : Results.Ok(restored);
});

api.MapDelete("/entries/{id:long}/permanent", async (long id, DeltaDb database, CancellationToken ct) =>
{
    var purged = await database.PurgeEntryAsync(id, ct);
    return purged ? Results.Ok(new { ok = true }) : Results.NotFound(new { error = "回收站中未找到该记录" });
});

api.MapGet("/trends", async (DeltaDb database, int? days, CancellationToken ct) =>
{
    var today = DateTime.Now.ToString("yyyy-MM-dd");
    var trends = await database.GetTrendsAsync(today, days ?? 30, ct);
    return Results.Ok(trends);
});

api.MapGet("/chat", async (DeltaDb database, int? limit, CancellationToken ct) =>
{
    var msgs = await database.GetMessagesAsync(limit ?? 500, ct);
    return Results.Ok(msgs);
});

api.MapPost("/chat", async (
    ChatRequest req,
    DeltaDb database,
    MediaStore media,
    AiClient ai,
    IConfiguration config,
    CancellationToken ct) =>
{
    var text = (req.Message ?? "").Trim();
    var hasMedia = req.MediaDataUrls is { Count: > 0 };
    if (string.IsNullOrWhiteSpace(text) && !hasMedia)
    {
        return Results.BadRequest(new { error = "消息不能为空。" });
    }

    var aiConfig = await database.GetAiConfigAsync(config, ct);
    var (_, routeKey, _) = aiConfig.ResolveRoute(hasMedia);
    if (string.IsNullOrWhiteSpace(routeKey))
    {
        return Results.BadRequest(new { error = "请先在设置中配置 AI API Key。" });
    }

    var today = DateTime.Now.ToString("yyyy-MM-dd");
    var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);
    var history = await database.GetMessagesAsync(12, ct);
    var snapshot = await database.BuildDynamicContextSnapshotAsync(today, ct);

    try
    {
        var parsed = await ai.ChatWithContextAsync(
            aiConfig,
            snapshot,
            today,
            history,
            text,
            req.MediaDataUrls ?? [],
            ct);

        var restoredEntries = new List<EntryDto>();
        foreach (var rid in parsed.RestoreIds.Distinct())
        {
            var restored = await database.RestoreEntryAsync(rid, ct);
            if (restored is not null)
            {
                restoredEntries.Add(restored);
            }
        }

        // Prevent LLMs from also emitting a duplicate new draft for an entry that was just restored.
        var entriesToInsert = restoredEntries.Count > 0 && mediaUrls.Count == 0
            ? parsed.Entries.Where(e => restoredEntries.All(r => r.Kind != e.Kind || r.OccurredDate != e.OccurredDate)).ToList()
            : parsed.Entries;

        var createdEntries = await InsertParsedEntriesAsync(
            database, entriesToInsert, text, mediaUrls, ct);

        var allAffected = restoredEntries.Concat(createdEntries).ToList();
        var userMsg = await database.InsertMessageAsync("user", text, mediaUrls, [], ct);
        var linkedIds = allAffected.Select(e => e.Id).ToList();
        var assistantMsg = await database.InsertMessageAsync("assistant", parsed.Reply, [], linkedIds, ct);

        return Results.Ok(new ChatReplyResponse(userMsg, assistantMsg, allAffected));
    }
    catch (Exception ex)
    {
        return Results.Json(new { error = ex.Message }, statusCode: StatusCodes.Status502BadGateway);
    }
});

api.MapDelete("/chat", async (DeltaDb database, CancellationToken ct) =>
{
    await database.ClearMessagesAsync(ct);
    return Results.Ok(new { ok = true });
});

api.MapGet("/settings", async (DeltaDb database, IConfiguration config, CancellationToken ct) =>
{
    var profile = await database.GetProfileAsync(ct);
    var ai = await database.GetAiConfigAsync(config, ct);
    return Results.Ok(new SettingsViewResponse(profile, ai.ToView()));
});

api.MapPut("/settings", async (UpdateSettingsRequest req, DeltaDb database, IConfiguration config, CancellationToken ct) =>
{
    if (req.Profile is not null)
    {
        await database.SaveProfileAsync(req.Profile, ct);
    }
    if (req.Ai is not null)
    {
        await database.SaveAiConfigAsync(req.Ai, config, ct);
    }

    var profile = await database.GetProfileAsync(ct);
    var ai = await database.GetAiConfigAsync(config, ct);
    return Results.Ok(new SettingsViewResponse(profile, ai.ToView()));
});

app.MapFallback(async context =>
{
    if (context.Request.Path.StartsWithSegments("/api") || context.Request.Path.StartsWithSegments("/uploads"))
    {
        context.Response.StatusCode = StatusCodes.Status404NotFound;
        return;
    }

    var indexPath = Path.Combine(app.Environment.WebRootPath ?? Path.Combine(app.Environment.ContentRootPath, "wwwroot"), "index.html");
    if (File.Exists(indexPath))
    {
        context.Response.Headers.CacheControl = "no-store, no-cache, must-revalidate";
        context.Response.ContentType = "text/html; charset=utf-8";
        await context.Response.SendFileAsync(indexPath);
        return;
    }

    context.Response.StatusCode = StatusCodes.Status200OK;
    await context.Response.WriteAsync("Delta API is running. Build frontend into wwwroot or run Vite dev server.");
});

app.Run();

static async Task<List<EntryDto>> InsertParsedEntriesAsync(
    DeltaDb database,
    List<AiClient.ExtractedEntry> items,
    string rawText,
    List<string> mediaUrls,
    CancellationToken ct)
{
    var hasExplicitMapping = mediaUrls.Count > 0 && items.Any(item =>
        item.MediaIndexes.Any(idx => idx >= 0 && idx < mediaUrls.Count));

    var created = new List<EntryDto>(items.Count);
    for (var i = 0; i < items.Count; i++)
    {
        var item = items[i];
        var entryMedia = hasExplicitMapping
            ? item.MediaIndexes
                .Where(idx => idx >= 0 && idx < mediaUrls.Count)
                .Distinct()
                .Select(idx => mediaUrls[idx])
                .ToList()
            : (i == 0 ? mediaUrls : []);

        var entryAt = $"{item.OccurredDate}T{DateTime.Now.AddSeconds(i):HH:mm:ss}";
        var entry = await database.InsertEntryAsync(
            item.OccurredDate,
            entryAt,
            item.Kind,
            rawText,
            entryMedia,
            item.Summary,
            item.Payload,
            item.AiComment,
            EntryStatuses.Draft,
            ct);
        created.Add(entry);
    }

    return created;
}

static string GuessSimpleKind(string rawText, out JsonElement payload)
{
    var weightMatch = Regex.Match(rawText, @"^\s*(?:体重\s*[:：]?\s*)?(\d{2,3}(?:\.\d{1,2})?)\s*(斤|kg|公斤)?\s*$", RegexOptions.IgnoreCase);
    if (weightMatch.Success && double.TryParse(weightMatch.Groups[1].Value, out var val))
    {
        var unit = weightMatch.Groups[2].Value.ToLowerInvariant();
        var isKg = unit is "kg" or "公斤" || (string.IsNullOrEmpty(unit) && val < 100);
        var jin = isKg ? Math.Round(val * 2.0, 2) : Math.Round(val, 2);
        var kg = Math.Round(jin / 2.0, 2);
        payload = JsonDocument.Parse(JsonSerializer.Serialize(new { jin, kg })).RootElement.Clone();
        return EntryKinds.Weight;
    }

    payload = JsonDocument.Parse("{}").RootElement.Clone();
    return EntryKinds.Note;
}

static string BuildManualSummary(string kind, string rawText, JsonElement payload)
{
    if (kind == EntryKinds.Weight && payload.TryGetProperty("jin", out var jinEl))
    {
        return $"空腹体重 {jinEl.GetDouble():0.##} 斤";
    }
    if (string.IsNullOrWhiteSpace(rawText))
    {
        return kind switch
        {
            EntryKinds.Meal => "饮食记录",
            EntryKinds.Workout => "运动记录",
            EntryKinds.Weight => "体重记录",
            _ => "图片记录"
        };
    }
    var clean = rawText.ReplaceLineEndings(" ").Trim();
    return clean.Length <= 28 ? clean : clean[..28] + "…";
}

static void LoadDotEnvIfPresent()
{
    var dir = new DirectoryInfo(Directory.GetCurrentDirectory());
    for (var i = 0; i < 4 && dir is not null; i++, dir = dir.Parent)
    {
        var envFile = Path.Combine(dir.FullName, ".env");
        if (!File.Exists(envFile)) continue;

        foreach (var rawLine in File.ReadAllLines(envFile))
        {
            var line = rawLine.Trim();
            if (string.IsNullOrEmpty(line) || line.StartsWith('#')) continue;
            var eq = line.IndexOf('=');
            if (eq <= 0) continue;
            var key = line[..eq].Trim();
            var val = line[(eq + 1)..].Trim().Trim('"').Trim('\'');
            if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable(key)))
            {
                Environment.SetEnvironmentVariable(key, val);
            }
        }
        break;
    }
}

public partial class Program;
