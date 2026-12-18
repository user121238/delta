using System.Globalization;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Delta.Api.Data;
using Delta.Api.Models;
using Delta.Api.Services;
using Microsoft.AspNetCore.Http.Features;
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

var accessPin = (builder.Configuration["DELTA_ACCESS_PIN"] ?? "").Trim();
var pinEnabled = !string.IsNullOrEmpty(accessPin);
var expectedAuthToken = pinEnabled ? ComputePinToken(accessPin, dataDir) : "";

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

app.Use(async (context, next) =>
{
    if (!pinEnabled)
    {
        await next();
        return;
    }

    var path = context.Request.Path;
    var isProtectedApi = path.StartsWithSegments("/api")
        && !path.StartsWithSegments("/api/health")
        && !path.StartsWithSegments("/api/auth");
    var isProtectedMedia = path.StartsWithSegments("/uploads");

    if ((isProtectedApi || isProtectedMedia) && !IsAuthorized(context.Request, accessPin, expectedAuthToken))
    {
        context.Response.StatusCode = StatusCodes.Status401Unauthorized;
        if (isProtectedApi)
        {
            await context.Response.WriteAsJsonAsync(new { error = "NEED_PIN" });
        }
        return;
    }

    await next();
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
    now = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"),
    pinRequired = pinEnabled
}));

api.MapGet("/auth/status", (HttpContext context) => Results.Ok(new AuthStatusResponse(
    PinRequired: pinEnabled,
    Authenticated: !pinEnabled || IsAuthorized(context.Request, accessPin, expectedAuthToken))));

api.MapPost("/auth/login", (AuthLoginRequest req, HttpContext context) =>
{
    if (!pinEnabled)
    {
        return Results.Ok(new { ok = true });
    }
    var candidate = (req.Pin ?? "").Trim();
    if (!FixedTimeEqualsUtf8(candidate, accessPin))
    {
        return Results.Json(new { error = "访问密码错误" }, statusCode: StatusCodes.Status401Unauthorized);
    }

    context.Response.Cookies.Append("delta_auth", expectedAuthToken, new CookieOptions
    {
        HttpOnly = true,
        SameSite = SameSiteMode.Lax,
        Path = "/",
        MaxAge = TimeSpan.FromDays(90)
    });
    return Results.Ok(new { ok = true });
});

api.MapPost("/auth/logout", (HttpContext context) =>
{
    context.Response.Cookies.Delete("delta_auth", new CookieOptions { Path = "/" });
    return Results.Ok(new { ok = true });
});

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

    if (!req.UseAi)
    {
        var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);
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
        var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);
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

        var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);
        var created = await ApplyParsedEntriesAsync(
            database, parsed.Entries, rawText, mediaUrls, allowedHistoryMedia: null, ct);

        return Results.Ok(new CreateLogResponse(parsed.Reply, created, AiUsed: true));
    }
    catch (Exception ex)
    {
        return Results.Json(new { error = ex.Message }, statusCode: StatusCodes.Status502BadGateway);
    }
});

api.MapPost("/entries/confirm-all", async (ConfirmDraftsRequest? req, DeltaDb database, CancellationToken ct) =>
{
    var confirmedCount = await database.ConfirmDraftsAsync(req?.Ids, ct);
    return Results.Ok(new { confirmedCount });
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

api.MapDelete("/entries/{id:long}/permanent", async (long id, DeltaDb database, MediaStore media, CancellationToken ct) =>
{
    var purged = await database.PurgeEntryAsync(id, ct);
    if (!purged)
    {
        return Results.NotFound(new { error = "回收站中未找到该记录" });
    }
    var referenced = await database.GetAllReferencedMediaUrlsAsync(ct);
    media.CleanupOrphanFiles(referenced);
    return Results.Ok(new { ok = true });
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

        var mediaUrls = await media.SaveDataUrlsAsync(req.MediaDataUrls, ct);

        var restoredEntries = new List<EntryDto>();
        foreach (var rid in parsed.RestoreIds.Distinct())
        {
            var restored = await database.RestoreEntryAsync(rid, ct);
            if (restored is not null)
            {
                restoredEntries.Add(restored);
            }
        }

        foreach (var did in parsed.DeleteIds.Distinct())
        {
            await database.DeleteEntryAsync(did, ct);
        }

        // Prevent LLMs from also emitting a duplicate new draft for an entry that was just restored.
        var entriesToApply = restoredEntries.Count > 0 && mediaUrls.Count == 0
            ? parsed.Entries.Where(e => restoredEntries.All(r => r.Kind != e.Kind || r.OccurredDate != e.OccurredDate)).ToList()
            : parsed.Entries;

        var historyMedia = history
            .SelectMany(h => h.MediaUrls)
            .Where(u => !string.IsNullOrWhiteSpace(u))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        var createdEntries = await ApplyParsedEntriesAsync(
            database, entriesToApply, text, mediaUrls, historyMedia, ct);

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

api.MapDelete("/chat", async (DeltaDb database, MediaStore media, CancellationToken ct) =>
{
    await database.ClearMessagesAsync(ct);
    var referenced = await database.GetAllReferencedMediaUrlsAsync(ct);
    media.CleanupOrphanFiles(referenced);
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

api.MapPost("/settings/reset-ai", async (DeltaDb database, IConfiguration config, CancellationToken ct) =>
{
    await database.ResetAiConfigAsync(ct);
    var profile = await database.GetProfileAsync(ct);
    var ai = await database.GetAiConfigAsync(config, ct);
    return Results.Ok(new SettingsViewResponse(profile, ai.ToView()));
});

api.MapGet("/export", async (HttpContext context, DeltaDb database, MediaStore media, CancellationToken ct) =>
{
    var tempDir = Path.Combine(Path.GetTempPath(), $"delta-export-{Guid.NewGuid():N}");
    Directory.CreateDirectory(tempDir);
    context.Response.OnCompleted(() =>
    {
        try { Directory.Delete(tempDir, recursive: true); } catch { /* ignore cleanup failure */ }
        return Task.CompletedTask;
    });

    var dbCopyPath = Path.Combine(tempDir, "delta-backup.db");
    await database.CreateBackupCopyAsync(dbCopyPath, ct);

    var snapshot = await database.ExportSnapshotAsync(ct);
    var jsonBytes = JsonSerializer.SerializeToUtf8Bytes(snapshot, new JsonSerializerOptions(JsonSerializerDefaults.Web)
    {
        WriteIndented = true
    });

    var zipPath = Path.Combine(tempDir, "archive.zip");
    using (var zipStream = File.Create(zipPath))
    using (var archive = new ZipArchive(zipStream, ZipArchiveMode.Create))
    {
        archive.CreateEntryFromFile(dbCopyPath, "delta-backup.db", CompressionLevel.Fastest);

        var jsonEntry = archive.CreateEntry("export.json", CompressionLevel.Fastest);
        await using (var entryStream = jsonEntry.Open())
        {
            await entryStream.WriteAsync(jsonBytes, ct);
        }

        if (Directory.Exists(media.UploadsRoot))
        {
            foreach (var filePath in Directory.EnumerateFiles(media.UploadsRoot, "*", SearchOption.AllDirectories))
            {
                var rel = Path.GetRelativePath(media.UploadsRoot, filePath).Replace('\\', '/');
                archive.CreateEntryFromFile(filePath, $"uploads/{rel}", CompressionLevel.NoCompression);
            }
        }
    }

    var downloadName = $"delta-backup-{DateTime.Now:yyyyMMdd-HHmmss}.zip";
    context.Response.ContentType = "application/zip";
    context.Response.Headers.ContentDisposition = $"attachment; filename=\"{downloadName}\"";
    context.Response.ContentLength = new FileInfo(zipPath).Length;
    await context.Response.SendFileAsync(zipPath, ct);
});

api.MapPost("/import", async (HttpContext context, DeltaDb database, MediaStore media, CancellationToken ct) =>
{
    var maxSizeFeature = context.Features.Get<IHttpMaxRequestBodySizeFeature>();
    if (maxSizeFeature is not null && !maxSizeFeature.IsReadOnly)
    {
        maxSizeFeature.MaxRequestBodySize = 200_000_000;
    }

    var form = await context.Request.ReadFormAsync(ct);
    var file = form.Files.FirstOrDefault();
    if (file is null || file.Length == 0)
    {
        return Results.BadRequest(new { error = "请选择要导入的备份文件（.zip / .json / .db）。" });
    }

    var modeRaw = form["mode"].ToString().Trim().ToLowerInvariant();
    var replaceExisting = modeRaw == "replace";
    var mode = replaceExisting ? "replace" : "merge";

    var tempDir = Path.Combine(Path.GetTempPath(), $"delta-import-{Guid.NewGuid():N}");
    Directory.CreateDirectory(tempDir);
    try
    {
        var uploadPath = Path.Combine(tempDir, "upload.bin");
        await using (var fs = File.Create(uploadPath))
        {
            await file.CopyToAsync(fs, ct);
        }

        var ext = Path.GetExtension(file.FileName).ToLowerInvariant();
        if (string.IsNullOrEmpty(ext))
        {
            var header = new byte[16];
            await using var probe = File.OpenRead(uploadPath);
            var read = await probe.ReadAsync(header, ct);
            if (read >= 2 && header[0] == (byte)'P' && header[1] == (byte)'K') ext = ".zip";
            else if (read >= 15 && Encoding.ASCII.GetString(header, 0, 15) == "SQLite format 3") ext = ".db";
            else ext = ".json";
        }

        string? safetyBackup = null;
        if (replaceExisting)
        {
            safetyBackup = await database.CreateSafetyBackupAsync(ct);
        }

        var importedMedia = 0;

        if (ext == ".zip")
        {
            var unzipDir = Path.Combine(tempDir, "unzipped");
            Directory.CreateDirectory(unzipDir);
            var unzipRootFull = Path.GetFullPath(unzipDir) + Path.DirectorySeparatorChar;
            using (var archive = ZipFile.OpenRead(uploadPath))
            {
                foreach (var entry in archive.Entries)
                {
                    if (string.IsNullOrEmpty(entry.Name)) continue;
                    var destPath = Path.GetFullPath(Path.Combine(unzipDir, entry.FullName));
                    if (!destPath.StartsWith(unzipRootFull, StringComparison.OrdinalIgnoreCase))
                    {
                        return Results.BadRequest(new { error = "压缩包路径不合法，已拒绝导入。" });
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(destPath)!);
                    entry.ExtractToFile(destPath, overwrite: true);
                }
            }

            var extractedUploads = Path.Combine(unzipDir, "uploads");
            if (Directory.Exists(extractedUploads))
            {
                var uploadsRootFull = Path.GetFullPath(media.UploadsRoot) + Path.DirectorySeparatorChar;
                foreach (var srcFile in Directory.EnumerateFiles(extractedUploads, "*", SearchOption.AllDirectories))
                {
                    var rel = Path.GetRelativePath(extractedUploads, srcFile);
                    var targetFile = Path.GetFullPath(Path.Combine(media.UploadsRoot, rel));
                    if (!targetFile.StartsWith(uploadsRootFull, StringComparison.OrdinalIgnoreCase)) continue;
                    Directory.CreateDirectory(Path.GetDirectoryName(targetFile)!);
                    if (replaceExisting || !File.Exists(targetFile))
                    {
                        File.Copy(srcFile, targetFile, overwrite: replaceExisting);
                        importedMedia++;
                    }
                }
            }

            var extractedJson = Path.Combine(unzipDir, "export.json");
            var extractedDb = Path.Combine(unzipDir, "delta-backup.db");
            if (!File.Exists(extractedDb))
            {
                extractedDb = Path.Combine(unzipDir, "delta.db");
            }

            if (replaceExisting && File.Exists(extractedDb))
            {
                var (entriesCnt, trashCnt, msgsCnt, hasProfile) = await database.RestoreFromDbFileAsync(extractedDb, ct);
                return Results.Ok(new ImportResultResponse(mode, entriesCnt, trashCnt, msgsCnt, importedMedia, 0, hasProfile, safetyBackup));
            }

            ExportSnapshotDto? snapshot = null;
            if (File.Exists(extractedJson))
            {
                await using var js = File.OpenRead(extractedJson);
                snapshot = await JsonSerializer.DeserializeAsync<ExportSnapshotDto>(js, DeltaDb.JsonOpts, ct);
            }
            else if (File.Exists(extractedDb))
            {
                snapshot = await database.ReadSnapshotFromDbFileAsync(extractedDb, ct);
            }

            if (snapshot is null)
            {
                return Results.BadRequest(new { error = "压缩包内未找到 export.json 或 delta-backup.db。" });
            }

            var (eCnt, tCnt, mCnt, skipped, prof) = await database.ImportSnapshotAsync(snapshot, replaceExisting, ct);
            return Results.Ok(new ImportResultResponse(mode, eCnt, tCnt, mCnt, importedMedia, skipped, prof, safetyBackup));
        }

        if (ext == ".db")
        {
            if (replaceExisting)
            {
                var (entriesCnt, trashCnt, msgsCnt, hasProfile) = await database.RestoreFromDbFileAsync(uploadPath, ct);
                return Results.Ok(new ImportResultResponse(mode, entriesCnt, trashCnt, msgsCnt, 0, 0, hasProfile, safetyBackup));
            }

            var dbSnapshot = await database.ReadSnapshotFromDbFileAsync(uploadPath, ct);
            var (eCnt, tCnt, mCnt, skipped, prof) = await database.ImportSnapshotAsync(dbSnapshot, replaceExisting: false, ct);
            return Results.Ok(new ImportResultResponse(mode, eCnt, tCnt, mCnt, 0, skipped, prof, safetyBackup));
        }

        if (ext == ".json")
        {
            await using var js = File.OpenRead(uploadPath);
            var jsonSnapshot = await JsonSerializer.DeserializeAsync<ExportSnapshotDto>(js, DeltaDb.JsonOpts, ct);
            if (jsonSnapshot is null)
            {
                return Results.BadRequest(new { error = "JSON 备份格式无效。" });
            }
            var (eCnt, tCnt, mCnt, skipped, prof) = await database.ImportSnapshotAsync(jsonSnapshot, replaceExisting, ct);
            return Results.Ok(new ImportResultResponse(mode, eCnt, tCnt, mCnt, 0, skipped, prof, safetyBackup));
        }

        return Results.BadRequest(new { error = $"不支持的备份文件格式：{ext}（请上传 .zip / .json / .db）。" });
    }
    catch (Exception ex) when (ex is JsonException or InvalidDataException or InvalidOperationException)
    {
        return Results.BadRequest(new { error = $"导入失败：{ex.Message}" });
    }
    finally
    {
        try { Directory.Delete(tempDir, recursive: true); } catch { /* ignore cleanup failure */ }
    }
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

static async Task<List<EntryDto>> ApplyParsedEntriesAsync(
    DeltaDb database,
    List<AiClient.ExtractedEntry> items,
    string rawText,
    List<string> mediaUrls,
    List<string>? allowedHistoryMedia,
    CancellationToken ct)
{
    var hasExplicitMapping = mediaUrls.Count > 0 && items.Any(item =>
        item.MediaIndexes.Any(idx => idx >= 0 && idx < mediaUrls.Count));

    var affected = new List<EntryDto>(items.Count);
    for (var i = 0; i < items.Count; i++)
    {
        var item = items[i];
        List<string> entryMedia;
        if (mediaUrls.Count > 0)
        {
            entryMedia = hasExplicitMapping
                ? item.MediaIndexes
                    .Where(idx => idx >= 0 && idx < mediaUrls.Count)
                    .Distinct()
                    .Select(idx => mediaUrls[idx])
                    .ToList()
                : (i == 0 ? mediaUrls : []);
        }
        else if (allowedHistoryMedia is { Count: > 0 } && item.MediaUrls is { Count: > 0 })
        {
            entryMedia = item.MediaUrls
                .Select(candidate => allowedHistoryMedia.FirstOrDefault(h =>
                    string.Equals(h, candidate, StringComparison.OrdinalIgnoreCase) ||
                    h.EndsWith("/" + candidate.TrimStart('/'), StringComparison.OrdinalIgnoreCase)))
                .Where(matched => matched is not null)
                .Distinct(StringComparer.OrdinalIgnoreCase)
                .Cast<string>()
                .ToList();
        }
        else
        {
            entryMedia = [];
        }

        var hasParsedTime = TimeOnly.TryParseExact(
            item.OccurredTime,
            ["HH:mm:ss", "HH:mm", "H:mm"],
            CultureInfo.InvariantCulture,
            DateTimeStyles.None,
            out var parsedTime);

        if (item.ReplaceEntryId is > 0)
        {
            var existing = await database.GetEntryByIdAsync(item.ReplaceEntryId.Value, includeDeleted: false, ct);
            if (existing is not null)
            {
                var updatedMedia = entryMedia.Count > 0 ? entryMedia : existing.MediaUrls;
                var updatedAt = hasParsedTime
                    ? $"{item.OccurredDate}T{parsedTime.Add(TimeSpan.FromSeconds(i)).ToString("HH:mm:ss", CultureInfo.InvariantCulture)}"
                    : item.OccurredDate == existing.OccurredDate
                        ? existing.OccurredAt
                        : $"{item.OccurredDate}T{DateTime.Now.AddSeconds(i):HH:mm:ss}";
                var updatedRawText = mediaUrls.Count > 0 || string.IsNullOrWhiteSpace(existing.RawText)
                    ? rawText
                    : existing.RawText;

                var updated = await database.UpdateEntryAsync(
                    existing.Id,
                    new UpdateEntryRequest(
                        OccurredDate: item.OccurredDate,
                        OccurredAt: updatedAt,
                        Kind: item.Kind,
                        RawText: updatedRawText,
                        Summary: item.Summary,
                        Payload: item.Payload,
                        AiComment: item.AiComment,
                        Status: EntryStatuses.Draft,
                        MediaUrls: updatedMedia),
                    ct);
                if (updated is not null)
                {
                    affected.Add(updated);
                    continue;
                }
            }
        }

        var baseTime = hasParsedTime
            ? parsedTime.Add(TimeSpan.FromSeconds(i))
            : TimeOnly.FromDateTime(DateTime.Now.AddSeconds(i));

        var entryAt = $"{item.OccurredDate}T{baseTime.ToString("HH:mm:ss", CultureInfo.InvariantCulture)}";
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
        affected.Add(entry);
    }

    return affected;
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

static string ComputePinToken(string pin, string dataDir)
{
    var keyBytes = SHA256.HashData(Encoding.UTF8.GetBytes($"delta-pin-key:{Path.GetFullPath(dataDir)}:{pin}"));
    var sig = HMACSHA256.HashData(keyBytes, "delta-session-v1"u8.ToArray());
    return Convert.ToHexStringLower(sig);
}

static bool IsAuthorized(HttpRequest request, string accessPin, string expectedToken)
{
    if (request.Cookies.TryGetValue("delta_auth", out var cookieToken)
        && FixedTimeEqualsUtf8(cookieToken, expectedToken))
    {
        return true;
    }

    if (request.Headers.TryGetValue("X-Delta-Pin", out var pinHeader)
        && FixedTimeEqualsUtf8(pinHeader.ToString().Trim(), accessPin))
    {
        return true;
    }

    return false;
}

static bool FixedTimeEqualsUtf8(string left, string right)
{
    var a = Encoding.UTF8.GetBytes(left);
    var b = Encoding.UTF8.GetBytes(right);
    return a.Length > 0 && a.Length == b.Length && CryptographicOperations.FixedTimeEquals(a, b);
}

public partial class Program;
