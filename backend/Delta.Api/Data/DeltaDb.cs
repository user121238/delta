using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Delta.Api.Models;
using Microsoft.Data.Sqlite;

namespace Delta.Api.Data;

public sealed class DeltaDb
{
    public static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = false
    };

    private readonly string _dataDir;
    private readonly string _dbPath;
    private readonly string _connectionString;

    public DeltaDb(string dataDir)
        : this(dataDir, Path.Combine(dataDir, "delta.db"), pooling: true)
    {
    }

    private DeltaDb(string dataDir, string dbPath, bool pooling)
    {
        Directory.CreateDirectory(dataDir);
        _dataDir = dataDir;
        _dbPath = dbPath;
        _connectionString = new SqliteConnectionStringBuilder
        {
            DataSource = _dbPath,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Cache = SqliteCacheMode.Shared,
            DefaultTimeout = 10,
            Pooling = pooling
        }.ToString();
    }

    private SqliteConnection OpenConnection()
    {
        var conn = new SqliteConnection(_connectionString);
        conn.Open();
        using var pragma = conn.CreateCommand();
        pragma.CommandText = "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA busy_timeout=5000;";
        pragma.ExecuteNonQuery();
        return conn;
    }

    public void Initialize()
    {
        using var conn = OpenConnection();
        using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            CREATE TABLE IF NOT EXISTS entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                occurred_date TEXT NOT NULL,
                occurred_at TEXT NOT NULL,
                kind TEXT NOT NULL,
                raw_text TEXT NOT NULL DEFAULT '',
                media_json TEXT NOT NULL DEFAULT '[]',
                summary TEXT NOT NULL DEFAULT '',
                payload_json TEXT NOT NULL DEFAULT '{}',
                ai_comment TEXT NOT NULL DEFAULT '',
                status TEXT NOT NULL DEFAULT 'confirmed',
                created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
            );

            CREATE INDEX IF NOT EXISTS idx_entries_date_at
                ON entries (occurred_date DESC, occurred_at DESC, id DESC);

            CREATE INDEX IF NOT EXISTS idx_entries_kind_date
                ON entries (kind, occurred_date DESC);

            CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                media_json TEXT NOT NULL DEFAULT '[]',
                linked_entry_ids_json TEXT NOT NULL DEFAULT '[]',
                created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
            );

            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """;
        cmd.ExecuteNonQuery();

        // Migrate existing databases to support soft-delete recycle bin
        using var pragma = conn.CreateCommand();
        pragma.CommandText = "PRAGMA table_info(entries);";
        var hasDeletedAt = false;
        using (var reader = pragma.ExecuteReader())
        {
            while (reader.Read())
            {
                if (string.Equals(reader.GetString(1), "deleted_at", StringComparison.OrdinalIgnoreCase))
                {
                    hasDeletedAt = true;
                    break;
                }
            }
        }
        if (!hasDeletedAt)
        {
            using var alter = conn.CreateCommand();
            alter.CommandText = "ALTER TABLE entries ADD COLUMN deleted_at TEXT NULL;";
            alter.ExecuteNonQuery();
        }
    }

    public async Task<List<EntryDto>> GetEntriesAsync(string? kind = null, string? fromDate = null, string? toDate = null, int limit = 150, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();

        var clauses = new List<string> { "deleted_at IS NULL" };
        if (!string.IsNullOrWhiteSpace(kind) && EntryKinds.All.Contains(kind))
        {
            clauses.Add("kind = $kind");
            cmd.Parameters.AddWithValue("$kind", kind);
        }
        if (!string.IsNullOrWhiteSpace(fromDate))
        {
            clauses.Add("occurred_date >= $fromDate");
            cmd.Parameters.AddWithValue("$fromDate", fromDate);
        }
        if (!string.IsNullOrWhiteSpace(toDate))
        {
            clauses.Add("occurred_date <= $toDate");
            cmd.Parameters.AddWithValue("$toDate", toDate);
        }

        var where = $"WHERE {string.Join(" AND ", clauses)}";
        cmd.CommandText = $"""
            SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status, created_at
            FROM entries
            {where}
            ORDER BY occurred_date DESC, occurred_at DESC, id DESC
            LIMIT $limit
            """;
        cmd.Parameters.AddWithValue("$limit", Math.Clamp(limit, 1, 100_000));

        var list = new List<EntryDto>();
        await using var reader = await cmd.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
        {
            list.Add(ReadEntry(reader));
        }
        return list;
    }

    public async Task<EntryDto?> GetEntryByIdAsync(long id, bool includeDeleted = false, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        var filter = includeDeleted ? "" : " AND deleted_at IS NULL";
        cmd.CommandText = $"""
            SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status, created_at
            FROM entries WHERE id = $id{filter}
            """;
        cmd.Parameters.AddWithValue("$id", id);

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct) ? ReadEntry(reader) : null;
    }

    public async Task<EntryDto> InsertEntryAsync(
        string occurredDate,
        string occurredAt,
        string kind,
        string rawText,
        List<string> mediaUrls,
        string summary,
        JsonElement payload,
        string aiComment,
        string status,
        CancellationToken ct = default)
    {
        var normalizedKind = EntryKinds.All.Contains(kind) ? kind : EntryKinds.Note;
        var normalizedStatus = status == EntryStatuses.Draft ? EntryStatuses.Draft : EntryStatuses.Confirmed;
        var normalizedPayload = NormalizePayloadJson(normalizedKind, payload);

        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            INSERT INTO entries (occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status)
            VALUES ($occurredDate, $occurredAt, $kind, $rawText, $mediaJson, $summary, $payloadJson, $aiComment, $status);
            SELECT last_insert_rowid();
            """;
        cmd.Parameters.AddWithValue("$occurredDate", occurredDate);
        cmd.Parameters.AddWithValue("$occurredAt", occurredAt);
        cmd.Parameters.AddWithValue("$kind", normalizedKind);
        cmd.Parameters.AddWithValue("$rawText", rawText ?? "");
        cmd.Parameters.AddWithValue("$mediaJson", JsonSerializer.Serialize(mediaUrls, JsonOpts));
        cmd.Parameters.AddWithValue("$summary", summary ?? "");
        cmd.Parameters.AddWithValue("$payloadJson", normalizedPayload);
        cmd.Parameters.AddWithValue("$aiComment", aiComment ?? "");
        cmd.Parameters.AddWithValue("$status", normalizedStatus);

        var id = Convert.ToInt64(await cmd.ExecuteScalarAsync(ct), CultureInfo.InvariantCulture);
        return (await GetEntryByIdAsync(id, includeDeleted: false, ct))!;
    }

    public async Task<EntryDto?> UpdateEntryAsync(long id, UpdateEntryRequest req, CancellationToken ct = default)
    {
        var existing = await GetEntryByIdAsync(id, includeDeleted: false, ct);
        if (existing is null) return null;

        var kind = !string.IsNullOrWhiteSpace(req.Kind) && EntryKinds.All.Contains(req.Kind) ? req.Kind : existing.Kind;
        var occurredDate = !string.IsNullOrWhiteSpace(req.OccurredDate) ? req.OccurredDate : existing.OccurredDate;
        var occurredAt = !string.IsNullOrWhiteSpace(req.OccurredAt) ? req.OccurredAt : existing.OccurredAt;
        var rawText = req.RawText ?? existing.RawText;
        var summary = req.Summary ?? existing.Summary;
        var aiComment = req.AiComment ?? existing.AiComment;
        var status = req.Status is EntryStatuses.Draft or EntryStatuses.Confirmed ? req.Status : existing.Status;
        var payloadJson = req.Payload.HasValue
            ? NormalizePayloadJson(kind, req.Payload.Value)
            : existing.Payload.GetRawText();
        var mediaJson = req.MediaUrls is not null
            ? JsonSerializer.Serialize(req.MediaUrls, JsonOpts)
            : JsonSerializer.Serialize(existing.MediaUrls, JsonOpts);

        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            UPDATE entries
            SET occurred_date = $occurredDate,
                occurred_at = $occurredAt,
                kind = $kind,
                raw_text = $rawText,
                media_json = $mediaJson,
                summary = $summary,
                payload_json = $payloadJson,
                ai_comment = $aiComment,
                status = $status
            WHERE id = $id
            """;
        cmd.Parameters.AddWithValue("$id", id);
        cmd.Parameters.AddWithValue("$occurredDate", occurredDate);
        cmd.Parameters.AddWithValue("$occurredAt", occurredAt);
        cmd.Parameters.AddWithValue("$kind", kind);
        cmd.Parameters.AddWithValue("$rawText", rawText);
        cmd.Parameters.AddWithValue("$mediaJson", mediaJson);
        cmd.Parameters.AddWithValue("$summary", summary);
        cmd.Parameters.AddWithValue("$payloadJson", payloadJson);
        cmd.Parameters.AddWithValue("$aiComment", aiComment);
        cmd.Parameters.AddWithValue("$status", status);
        await cmd.ExecuteNonQueryAsync(ct);

        return await GetEntryByIdAsync(id, includeDeleted: false, ct);
    }

    public async Task<EntryDto?> ToggleHalveMealAsync(long id, CancellationToken ct = default)
    {
        var existing = await GetEntryByIdAsync(id, includeDeleted: false, ct);
        if (existing is null || existing.Kind != EntryKinds.Meal) return null;

        var obj = JsonNode.Parse(existing.Payload.GetRawText()) as JsonObject ?? new JsonObject();
        var isHalved = obj["is_halved"]?.GetValue<bool>() == true;
        var factor = isHalved ? 2.0 : 0.5;

        ScaleIntField(obj, "kcal", factor);
        ScaleDoubleField(obj, "protein_g", factor);
        ScaleDoubleField(obj, "carbs_g", factor);
        ScaleDoubleField(obj, "fat_g", factor);

        if (obj["items"] is JsonArray items)
        {
            foreach (var itemNode in items)
            {
                if (itemNode is JsonObject itemObj)
                {
                    ScaleIntField(itemObj, "kcal", factor);
                }
            }
        }

        obj["is_halved"] = !isHalved;

        using var doc = JsonDocument.Parse(obj.ToJsonString());
        return await UpdateEntryAsync(id, new UpdateEntryRequest(Payload: doc.RootElement.Clone()), ct);
    }

    public async Task<bool> DeleteEntryAsync(long id, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "UPDATE entries SET deleted_at = datetime('now', 'localtime') WHERE id = $id AND deleted_at IS NULL";
        cmd.Parameters.AddWithValue("$id", id);
        return await cmd.ExecuteNonQueryAsync(ct) > 0;
    }

    public async Task<List<EntryDto>> GetDeletedEntriesAsync(int limit = 30, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status, created_at
            FROM entries
            WHERE deleted_at IS NOT NULL
            ORDER BY deleted_at DESC, id DESC
            LIMIT $limit
            """;
        cmd.Parameters.AddWithValue("$limit", Math.Clamp(limit, 1, 100_000));

        var list = new List<EntryDto>();
        await using var reader = await cmd.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
        {
            list.Add(ReadEntry(reader));
        }
        return list;
    }

    public async Task<EntryDto?> RestoreEntryAsync(long id, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "UPDATE entries SET deleted_at = NULL WHERE id = $id AND deleted_at IS NOT NULL";
        cmd.Parameters.AddWithValue("$id", id);
        var rows = await cmd.ExecuteNonQueryAsync(ct);
        return rows > 0 ? await GetEntryByIdAsync(id, includeDeleted: false, ct) : null;
    }

    public async Task<bool> PurgeEntryAsync(long id, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "DELETE FROM entries WHERE id = $id AND deleted_at IS NOT NULL";
        cmd.Parameters.AddWithValue("$id", id);
        return await cmd.ExecuteNonQueryAsync(ct) > 0;
    }

    public async Task<int> ConfirmDraftsAsync(IReadOnlyCollection<long>? ids = null, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();

        var validIds = ids?.Where(id => id > 0).Distinct().ToList() ?? [];
        if (validIds.Count > 0)
        {
            var paramNames = new List<string>(validIds.Count);
            for (var i = 0; i < validIds.Count; i++)
            {
                var p = $"$id{i}";
                paramNames.Add(p);
                cmd.Parameters.AddWithValue(p, validIds[i]);
            }
            cmd.CommandText = $"""
                UPDATE entries
                SET status = $confirmed
                WHERE deleted_at IS NULL
                  AND status = $draft
                  AND id IN ({string.Join(", ", paramNames)})
                """;
        }
        else
        {
            cmd.CommandText = """
                UPDATE entries
                SET status = $confirmed
                WHERE deleted_at IS NULL
                  AND status = $draft
                """;
        }

        cmd.Parameters.AddWithValue("$confirmed", EntryStatuses.Confirmed);
        cmd.Parameters.AddWithValue("$draft", EntryStatuses.Draft);
        return await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task<HashSet<string>> GetAllReferencedMediaUrlsAsync(CancellationToken ct = default)
    {
        var referenced = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        await using var conn = OpenConnection();

        foreach (var table in new[] { "entries", "messages" })
        {
            await using var cmd = conn.CreateCommand();
            cmd.CommandText = $"SELECT media_json FROM {table}";
            await using var reader = await cmd.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                foreach (var url in DeserializeStringList(reader.GetString(0)))
                {
                    if (!string.IsNullOrWhiteSpace(url))
                    {
                        referenced.Add(url.Trim());
                    }
                }
            }
        }

        return referenced;
    }

    public async Task<List<ChatMessageDto>> GetMessagesAsync(int limit = 50, CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            SELECT id, role, content, media_json, linked_entry_ids_json, created_at
            FROM (
                SELECT id, role, content, media_json, linked_entry_ids_json, created_at
                FROM messages
                ORDER BY id DESC
                LIMIT $limit
            )
            ORDER BY id ASC
            """;
        cmd.Parameters.AddWithValue("$limit", Math.Clamp(limit, 1, 100_000));

        var list = new List<ChatMessageDto>();
        await using var reader = await cmd.ExecuteReaderAsync(ct);
        while (await reader.ReadAsync(ct))
        {
            list.Add(new ChatMessageDto(
                reader.GetInt64(0),
                reader.GetString(1),
                reader.GetString(2),
                DeserializeStringList(reader.GetString(3)),
                DeserializeLongList(reader.GetString(4)),
                reader.GetString(5)));
        }
        return list;
    }

    public async Task<ChatMessageDto> InsertMessageAsync(
        string role,
        string content,
        List<string> mediaUrls,
        List<long> linkedEntryIds,
        CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            INSERT INTO messages (role, content, media_json, linked_entry_ids_json)
            VALUES ($role, $content, $mediaJson, $linkedJson);
            SELECT id, role, content, media_json, linked_entry_ids_json, created_at
            FROM messages WHERE id = last_insert_rowid();
            """;
        cmd.Parameters.AddWithValue("$role", role);
        cmd.Parameters.AddWithValue("$content", content);
        cmd.Parameters.AddWithValue("$mediaJson", JsonSerializer.Serialize(mediaUrls, JsonOpts));
        cmd.Parameters.AddWithValue("$linkedJson", JsonSerializer.Serialize(linkedEntryIds, JsonOpts));

        await using var reader = await cmd.ExecuteReaderAsync(ct);
        await reader.ReadAsync(ct);
        return new ChatMessageDto(
            reader.GetInt64(0),
            reader.GetString(1),
            reader.GetString(2),
            DeserializeStringList(reader.GetString(3)),
            DeserializeLongList(reader.GetString(4)),
            reader.GetString(5));
    }

    public async Task ClearMessagesAsync(CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "DELETE FROM messages";
        await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task<UserProfileDto> GetProfileAsync(CancellationToken ct = default)
    {
        var raw = await GetSettingAsync("profile", ct);
        if (!string.IsNullOrWhiteSpace(raw))
        {
            var parsed = JsonSerializer.Deserialize<UserProfileDto>(raw, JsonOpts);
            if (parsed is not null) return parsed;
        }

        return new UserProfileDto(
            Gender: "男",
            Age: 31,
            HeightCm: 165,
            BmrKcal: 1590,
            SedentaryTdeeKcal: 1900,
            TargetWeightJin: 132.0,
            DailyCalorieBudget: 1900,
            Preferences: "工作日上下班骑行通勤约20km；中午吃食堂；晚餐15分钟快手菜；希望稳步减脂不掉代谢");
    }

    public async Task SaveProfileAsync(UserProfileDto profile, CancellationToken ct = default)
    {
        await SetSettingAsync("profile", JsonSerializer.Serialize(profile, JsonOpts), ct);
    }

    public async Task<AiRuntimeConfig> GetAiConfigAsync(IConfiguration config, CancellationToken ct = default)
    {
        var raw = await GetSettingAsync("ai", ct);
        AiStoredConfig? stored = null;
        if (!string.IsNullOrWhiteSpace(raw))
        {
            stored = JsonSerializer.Deserialize<AiStoredConfig>(raw, JsonOpts);
        }

        var baseUrl = FirstNonEmpty(stored?.BaseUrl, config["AI_BASE_URL"], "https://api.deepseek.com/v1");
        var model = FirstNonEmpty(stored?.Model, config["AI_MODEL"], "deepseek-chat");

        var visionBaseUrl = FirstNonEmpty(stored?.VisionBaseUrl, config["AI_VISION_BASE_URL"], "");
        var visionModel = FirstNonEmpty(stored?.VisionModel, config["AI_VISION_MODEL"], "");

        var providerKeys = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var envBaseUrlNorm = NormalizeEndpointKey(config["AI_BASE_URL"]);
        var envApiKey = config["AI_API_KEY"]?.Trim() ?? "";
        if (!string.IsNullOrEmpty(envBaseUrlNorm) && !string.IsNullOrEmpty(envApiKey))
        {
            providerKeys[envBaseUrlNorm] = envApiKey;
        }
        var envVisionBaseUrlNorm = NormalizeEndpointKey(config["AI_VISION_BASE_URL"]);
        var envVisionApiKey = config["AI_VISION_API_KEY"]?.Trim() ?? "";
        if (!string.IsNullOrEmpty(envVisionBaseUrlNorm) && !string.IsNullOrEmpty(envVisionApiKey))
        {
            providerKeys[envVisionBaseUrlNorm] = envVisionApiKey;
        }
        if (stored?.ProviderKeys is not null)
        {
            foreach (var (k, v) in stored.ProviderKeys)
            {
                var nk = NormalizeEndpointKey(k);
                if (!string.IsNullOrEmpty(nk) && !string.IsNullOrWhiteSpace(v))
                {
                    providerKeys[nk] = v.Trim();
                }
            }
        }
        if (!string.IsNullOrWhiteSpace(stored?.BaseUrl) && !string.IsNullOrWhiteSpace(stored?.ApiKey))
        {
            providerKeys[NormalizeEndpointKey(stored.BaseUrl)] = stored.ApiKey.Trim();
        }
        if (!string.IsNullOrWhiteSpace(stored?.VisionBaseUrl) && !string.IsNullOrWhiteSpace(stored?.VisionApiKey))
        {
            providerKeys[NormalizeEndpointKey(stored.VisionBaseUrl)] = stored.VisionApiKey.Trim();
        }

        var baseUrlNorm = NormalizeEndpointKey(baseUrl);
        string apiKey;
        string primarySource;
        if (!string.IsNullOrWhiteSpace(stored?.ApiKey) && (string.IsNullOrWhiteSpace(stored.BaseUrl) || NormalizeEndpointKey(stored.BaseUrl) == baseUrlNorm))
        {
            apiKey = stored.ApiKey.Trim();
            primarySource = "database";
        }
        else if (stored?.ProviderKeys is not null && stored.ProviderKeys.TryGetValue(baseUrlNorm, out var dbMappedKey) && !string.IsNullOrWhiteSpace(dbMappedKey))
        {
            apiKey = dbMappedKey.Trim();
            primarySource = "database";
        }
        else if (baseUrlNorm == envBaseUrlNorm && !string.IsNullOrEmpty(envApiKey))
        {
            apiKey = envApiKey;
            primarySource = "env";
        }
        else if (baseUrlNorm == envVisionBaseUrlNorm && !string.IsNullOrEmpty(envVisionApiKey))
        {
            apiKey = envVisionApiKey;
            primarySource = "env";
        }
        else if (string.IsNullOrWhiteSpace(stored?.BaseUrl) && !string.IsNullOrEmpty(envApiKey))
        {
            apiKey = envApiKey;
            primarySource = "env";
        }
        else
        {
            apiKey = "";
            primarySource = "none";
        }

        var visionBaseNorm = NormalizeEndpointKey(string.IsNullOrWhiteSpace(visionBaseUrl) ? baseUrl : visionBaseUrl);
        string visionApiKey;
        string visionSource;
        if (!string.IsNullOrWhiteSpace(stored?.VisionApiKey) && (string.IsNullOrWhiteSpace(stored.VisionBaseUrl) || NormalizeEndpointKey(stored.VisionBaseUrl) == visionBaseNorm))
        {
            visionApiKey = stored.VisionApiKey.Trim();
            visionSource = "database";
        }
        else if (!string.IsNullOrWhiteSpace(visionBaseUrl) && stored?.ProviderKeys is not null && stored.ProviderKeys.TryGetValue(visionBaseNorm, out var dbVisionKey) && !string.IsNullOrWhiteSpace(dbVisionKey))
        {
            visionApiKey = dbVisionKey.Trim();
            visionSource = "database";
        }
        else if (visionBaseNorm == envVisionBaseUrlNorm && !string.IsNullOrEmpty(envVisionApiKey))
        {
            visionApiKey = envVisionApiKey;
            visionSource = "env";
        }
        else if (visionBaseNorm == envBaseUrlNorm && !string.IsNullOrEmpty(envApiKey) && !string.IsNullOrWhiteSpace(visionBaseUrl))
        {
            visionApiKey = envApiKey;
            visionSource = "env";
        }
        else if (!string.IsNullOrWhiteSpace(visionModel) && !string.IsNullOrWhiteSpace(apiKey))
        {
            visionApiKey = "";
            visionSource = "same_as_primary";
        }
        else
        {
            visionApiKey = "";
            visionSource = "none";
        }

        var savedKeysMasked = providerKeys.ToDictionary(
            kvp => kvp.Key,
            kvp => AiRuntimeConfig.MaskKey(kvp.Value),
            StringComparer.OrdinalIgnoreCase);

        var hasDbOverride = stored is not null && (
            !string.IsNullOrWhiteSpace(stored.BaseUrl) ||
            !string.IsNullOrWhiteSpace(stored.ApiKey) ||
            !string.IsNullOrWhiteSpace(stored.Model) ||
            !string.IsNullOrWhiteSpace(stored.VisionBaseUrl) ||
            !string.IsNullOrWhiteSpace(stored.VisionApiKey) ||
            !string.IsNullOrWhiteSpace(stored.VisionModel));

        return new AiRuntimeConfig(
            baseUrl,
            apiKey,
            model,
            visionBaseUrl,
            visionApiKey,
            visionModel,
            primarySource,
            visionSource,
            hasDbOverride,
            savedKeysMasked);
    }

    public async Task ResetAiConfigAsync(CancellationToken ct = default)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "DELETE FROM settings WHERE key = 'ai'";
        await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task CreateBackupCopyAsync(string destinationDbPath, CancellationToken ct = default)
    {
        await using var source = OpenConnection();
        await using var dest = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = destinationDbPath,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Pooling = false
        }.ToString());
        await dest.OpenAsync(ct);
        source.BackupDatabase(dest);
    }

    public async Task<ExportSnapshotDto> ExportSnapshotAsync(CancellationToken ct = default)
    {
        var profile = await GetProfileAsync(ct);
        var entries = await GetEntriesAsync(limit: 100_000, ct: ct);
        var trash = await GetDeletedEntriesAsync(limit: 100_000, ct: ct);
        var messages = await GetMessagesAsync(limit: 100_000, ct: ct);
        return new ExportSnapshotDto(
            DateTime.Now.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture),
            profile,
            entries,
            trash,
            messages);
    }

    public async Task<string> CreateSafetyBackupAsync(CancellationToken ct = default)
    {
        var backupDir = Path.Combine(_dataDir, "backups");
        Directory.CreateDirectory(backupDir);
        var fileName = $"delta-pre-import-{DateTime.Now:yyyyMMdd-HHmmss}.db";
        await CreateBackupCopyAsync(Path.Combine(backupDir, fileName), ct);

        // Keep only the 5 most recent pre-import snapshots to avoid unbounded disk growth.
        foreach (var stale in Directory.GetFiles(backupDir, "delta-pre-import-*.db")
                     .OrderByDescending(Path.GetFileName, StringComparer.Ordinal)
                     .Skip(5))
        {
            try { File.Delete(stale); } catch { /* ignore cleanup failure */ }
        }

        return fileName;
    }

    public async Task<ExportSnapshotDto> ReadSnapshotFromDbFileAsync(string dbFilePath, CancellationToken ct = default)
    {
        await ValidateDeltaDbFileAsync(dbFilePath, ct);
        var tempDb = new DeltaDb(Path.GetDirectoryName(dbFilePath)!, dbFilePath, pooling: false);
        tempDb.Initialize();
        return await tempDb.ExportSnapshotAsync(ct);
    }

    public async Task<(int Entries, int Trash, int Messages, bool HasProfile)> RestoreFromDbFileAsync(
        string sourceDbPath,
        CancellationToken ct = default)
    {
        await ValidateDeltaDbFileAsync(sourceDbPath, ct);

        await using (var source = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = sourceDbPath,
            Mode = SqliteOpenMode.ReadOnly,
            Pooling = false
        }.ToString()))
        await using (var dest = OpenConnection())
        {
            await source.OpenAsync(ct);
            source.BackupDatabase(dest);
        }

        Initialize();

        var entries = await GetEntriesAsync(limit: 100_000, ct: ct);
        var trash = await GetDeletedEntriesAsync(limit: 100_000, ct: ct);
        var messages = await GetMessagesAsync(limit: 100_000, ct: ct);
        var hasProfile = !string.IsNullOrWhiteSpace(await GetSettingAsync("profile", ct));
        return (entries.Count, trash.Count, messages.Count, hasProfile);
    }

    public async Task<(int Entries, int Trash, int Messages, int Skipped, bool ProfileRestored)> ImportSnapshotAsync(
        ExportSnapshotDto snapshot,
        bool replaceExisting,
        CancellationToken ct = default)
    {
        var importedEntries = 0;
        var importedTrash = 0;
        var importedMessages = 0;
        var skipped = 0;
        var profileRestored = false;

        if (snapshot.Profile is not null)
        {
            if (replaceExisting || string.IsNullOrWhiteSpace(await GetSettingAsync("profile", ct)))
            {
                await SaveProfileAsync(snapshot.Profile, ct);
                profileRestored = true;
            }
        }

        await using var conn = OpenConnection();
        await using var tx = conn.BeginTransaction();

        if (replaceExisting)
        {
            await using var clearCmd = conn.CreateCommand();
            clearCmd.Transaction = tx;
            clearCmd.CommandText = "DELETE FROM entries; DELETE FROM messages;";
            await clearCmd.ExecuteNonQueryAsync(ct);
        }

        var existingEntries = new Dictionary<(string OccurredAt, string Kind, string Summary), long>();
        if (!replaceExisting)
        {
            await using var loadEntries = conn.CreateCommand();
            loadEntries.Transaction = tx;
            loadEntries.CommandText = "SELECT id, occurred_at, kind, summary FROM entries";
            await using var reader = await loadEntries.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                var key = (reader.GetString(1), reader.GetString(2), reader.GetString(3));
                existingEntries.TryAdd(key, reader.GetInt64(0));
            }
        }

        var idMap = new Dictionary<long, long>();

        async Task<(bool Inserted, long NewId)> UpsertEntryAsync(EntryDto e, bool isDeleted)
        {
            var kind = EntryKinds.All.Contains(e.Kind) ? e.Kind : EntryKinds.Note;
            var status = e.Status == EntryStatuses.Draft ? EntryStatuses.Draft : EntryStatuses.Confirmed;
            var payloadJson = NormalizePayloadJson(kind, e.Payload);
            var mediaJson = JsonSerializer.Serialize(e.MediaUrls ?? [], JsonOpts);
            var createdAt = string.IsNullOrWhiteSpace(e.CreatedAt)
                ? DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)
                : e.CreatedAt;

            var key = (e.OccurredAt ?? "", kind, e.Summary ?? "");
            if (!replaceExisting && existingEntries.TryGetValue(key, out var existingId))
            {
                if (e.Id > 0) idMap[e.Id] = existingId;
                return (false, existingId);
            }

            await using var ins = conn.CreateCommand();
            ins.Transaction = tx;
            if (replaceExisting && e.Id > 0)
            {
                ins.CommandText = """
                    INSERT INTO entries (id, occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status, created_at, deleted_at)
                    VALUES ($id, $occurredDate, $occurredAt, $kind, $rawText, $mediaJson, $summary, $payloadJson, $aiComment, $status, $createdAt, $deletedAt);
                    """;
                ins.Parameters.AddWithValue("$id", e.Id);
            }
            else
            {
                ins.CommandText = """
                    INSERT INTO entries (occurred_date, occurred_at, kind, raw_text, media_json, summary, payload_json, ai_comment, status, created_at, deleted_at)
                    VALUES ($occurredDate, $occurredAt, $kind, $rawText, $mediaJson, $summary, $payloadJson, $aiComment, $status, $createdAt, $deletedAt);
                    SELECT last_insert_rowid();
                    """;
            }

            ins.Parameters.AddWithValue("$occurredDate", e.OccurredDate ?? "");
            ins.Parameters.AddWithValue("$occurredAt", e.OccurredAt ?? "");
            ins.Parameters.AddWithValue("$kind", kind);
            ins.Parameters.AddWithValue("$rawText", e.RawText ?? "");
            ins.Parameters.AddWithValue("$mediaJson", mediaJson);
            ins.Parameters.AddWithValue("$summary", e.Summary ?? "");
            ins.Parameters.AddWithValue("$payloadJson", payloadJson);
            ins.Parameters.AddWithValue("$aiComment", e.AiComment ?? "");
            ins.Parameters.AddWithValue("$status", status);
            ins.Parameters.AddWithValue("$createdAt", createdAt);
            ins.Parameters.AddWithValue("$deletedAt", isDeleted ? createdAt : DBNull.Value);

            var newId = replaceExisting && e.Id > 0
                ? (await ins.ExecuteNonQueryAsync(ct) >= 0 ? e.Id : e.Id)
                : Convert.ToInt64(await ins.ExecuteScalarAsync(ct), CultureInfo.InvariantCulture);

            existingEntries[key] = newId;
            if (e.Id > 0) idMap[e.Id] = newId;
            return (true, newId);
        }

        foreach (var entry in snapshot.Entries ?? [])
        {
            var (inserted, _) = await UpsertEntryAsync(entry, isDeleted: false);
            if (inserted) importedEntries++;
            else skipped++;
        }

        foreach (var trashed in snapshot.TrashEntries ?? [])
        {
            var (inserted, _) = await UpsertEntryAsync(trashed, isDeleted: true);
            if (inserted) importedTrash++;
            else skipped++;
        }

        var existingMsgs = new HashSet<(string CreatedAt, string Role, string Content)>();
        if (!replaceExisting)
        {
            await using var loadMsgs = conn.CreateCommand();
            loadMsgs.Transaction = tx;
            loadMsgs.CommandText = "SELECT created_at, role, content FROM messages";
            await using var reader = await loadMsgs.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct))
            {
                existingMsgs.Add((reader.GetString(0), reader.GetString(1), reader.GetString(2)));
            }
        }

        foreach (var msg in snapshot.Messages ?? [])
        {
            var role = msg.Role == "assistant" ? "assistant" : "user";
            var content = msg.Content ?? "";
            var createdAt = string.IsNullOrWhiteSpace(msg.CreatedAt)
                ? DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)
                : msg.CreatedAt;

            var key = (createdAt, role, content);
            if (!replaceExisting && existingMsgs.Contains(key))
            {
                skipped++;
                continue;
            }

            var mappedLinked = (msg.LinkedEntryIds ?? [])
                .Select(oldId => idMap.TryGetValue(oldId, out var mappedId) ? mappedId : oldId)
                .Distinct()
                .ToList();

            await using var insMsg = conn.CreateCommand();
            insMsg.Transaction = tx;
            insMsg.CommandText = """
                INSERT INTO messages (role, content, media_json, linked_entry_ids_json, created_at)
                VALUES ($role, $content, $mediaJson, $linkedJson, $createdAt);
                """;
            insMsg.Parameters.AddWithValue("$role", role);
            insMsg.Parameters.AddWithValue("$content", content);
            insMsg.Parameters.AddWithValue("$mediaJson", JsonSerializer.Serialize(msg.MediaUrls ?? [], JsonOpts));
            insMsg.Parameters.AddWithValue("$linkedJson", JsonSerializer.Serialize(mappedLinked, JsonOpts));
            insMsg.Parameters.AddWithValue("$createdAt", createdAt);
            await insMsg.ExecuteNonQueryAsync(ct);

            existingMsgs.Add(key);
            importedMessages++;
        }

        await tx.CommitAsync(ct);
        return (importedEntries, importedTrash, importedMessages, skipped, profileRestored);
    }

    private static async Task ValidateDeltaDbFileAsync(string dbFilePath, CancellationToken ct)
    {
        await using var conn = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = dbFilePath,
            Mode = SqliteOpenMode.ReadOnly,
            Pooling = false
        }.ToString());
        await conn.OpenAsync(ct);
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name IN ('entries', 'messages', 'settings')";
        var count = Convert.ToInt32(await cmd.ExecuteScalarAsync(ct), CultureInfo.InvariantCulture);
        if (count < 3)
        {
            throw new InvalidOperationException("所选数据库文件不是有效的 Delta 备份。");
        }
    }

    public async Task SaveAiConfigAsync(AiConfigUpdate update, IConfiguration config, CancellationToken ct = default)
    {
        var current = await GetAiConfigAsync(config, ct);
        var raw = await GetSettingAsync("ai", ct);
        var stored = !string.IsNullOrWhiteSpace(raw)
            ? JsonSerializer.Deserialize<AiStoredConfig>(raw, JsonOpts) ?? new AiStoredConfig()
            : new AiStoredConfig();

        var nextBaseUrl = update.BaseUrl is not null ? update.BaseUrl.Trim() : stored.BaseUrl ?? current.BaseUrl;
        var nextModel = update.Model is not null ? update.Model.Trim() : stored.Model ?? current.Model;
        var providerKeys = new Dictionary<string, string>(
            stored.ProviderKeys ?? new Dictionary<string, string>(),
            StringComparer.OrdinalIgnoreCase);

        if (!string.IsNullOrWhiteSpace(stored.BaseUrl) && !string.IsNullOrWhiteSpace(stored.ApiKey))
        {
            providerKeys[NormalizeEndpointKey(stored.BaseUrl)] = stored.ApiKey.Trim();
        }
        if (!string.IsNullOrWhiteSpace(stored.VisionBaseUrl) && !string.IsNullOrWhiteSpace(stored.VisionApiKey))
        {
            providerKeys[NormalizeEndpointKey(stored.VisionBaseUrl)] = stored.VisionApiKey.Trim();
        }

        var normNextBase = NormalizeEndpointKey(nextBaseUrl);
        string? nextApiKey;
        if (update.ApiKey is not null && !update.ApiKey.Contains("****", StringComparison.Ordinal))
        {
            nextApiKey = string.IsNullOrWhiteSpace(update.ApiKey) ? null : update.ApiKey.Trim();
            if (!string.IsNullOrEmpty(nextApiKey) && !string.IsNullOrEmpty(normNextBase))
            {
                providerKeys[normNextBase] = nextApiKey;
            }
        }
        else if (!string.IsNullOrEmpty(normNextBase) && providerKeys.TryGetValue(normNextBase, out var mappedPrimary))
        {
            nextApiKey = mappedPrimary;
        }
        else
        {
            nextApiKey = null;
        }

        var nextVisionBaseUrl = update.VisionBaseUrl is not null ? update.VisionBaseUrl.Trim() : stored.VisionBaseUrl;
        var nextVisionModel = update.VisionModel is not null ? update.VisionModel.Trim() : stored.VisionModel;
        var normNextVisionBase = NormalizeEndpointKey(nextVisionBaseUrl);
        string? nextVisionApiKey;
        if (update.VisionApiKey is not null && !update.VisionApiKey.Contains("****", StringComparison.Ordinal))
        {
            nextVisionApiKey = string.IsNullOrWhiteSpace(update.VisionApiKey) ? null : update.VisionApiKey.Trim();
            if (!string.IsNullOrEmpty(nextVisionApiKey) && !string.IsNullOrEmpty(normNextVisionBase))
            {
                providerKeys[normNextVisionBase] = nextVisionApiKey;
            }
        }
        else if (!string.IsNullOrEmpty(normNextVisionBase) && providerKeys.TryGetValue(normNextVisionBase, out var mappedVision))
        {
            nextVisionApiKey = mappedVision;
        }
        else
        {
            nextVisionApiKey = null;
        }

        var next = new AiStoredConfig(
            nextBaseUrl,
            nextApiKey,
            nextModel,
            nextVisionBaseUrl,
            nextVisionApiKey,
            nextVisionModel,
            providerKeys);

        await SetSettingAsync("ai", JsonSerializer.Serialize(next, JsonOpts), ct);
    }

    public async Task<TrendsResponse> GetTrendsAsync(string todayDate, int days = 30, CancellationToken ct = default)
    {
        var profile = await GetProfileAsync(ct);
        var fromDate = DateOnly.ParseExact(todayDate, "yyyy-MM-dd", CultureInfo.InvariantCulture)
            .AddDays(-Math.Clamp(days, 7, 120))
            .ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

        var entries = await GetEntriesAsync(fromDate: fromDate, toDate: todayDate, limit: 500, ct: ct);

        // Weight points sorted ascending for moving average
        var weightRaw = entries
            .Where(e => e.Kind == EntryKinds.Weight && e.Status == EntryStatuses.Confirmed)
            .Select(e => (
                Date: e.OccurredDate,
                Jin: TryGetDouble(e.Payload, "jin"),
                Note: string.IsNullOrWhiteSpace(e.Summary) ? e.RawText : e.Summary
            ))
            .Where(x => x.Jin is > 0)
            .GroupBy(x => x.Date)
            .Select(g => g.First())
            .OrderBy(x => x.Date, StringComparer.Ordinal)
            .ToList();

        var weightPoints = new List<WeightPointDto>(weightRaw.Count);
        for (var i = 0; i < weightRaw.Count; i++)
        {
            var currentDate = DateOnly.ParseExact(weightRaw[i].Date, "yyyy-MM-dd", CultureInfo.InvariantCulture);
            var window = weightRaw
                .Where(w =>
                {
                    var d = DateOnly.ParseExact(w.Date, "yyyy-MM-dd", CultureInfo.InvariantCulture);
                    return d <= currentDate && d >= currentDate.AddDays(-6);
                })
                .Select(w => w.Jin!.Value)
                .ToList();

            var avg7 = window.Count > 0 ? Math.Round(window.Average(), 2) : (double?)null;
            weightPoints.Add(new WeightPointDto(weightRaw[i].Date, Math.Round(weightRaw[i].Jin!.Value, 2), avg7, weightRaw[i].Note));
        }

        // Calorie days (last 14 days)
        var end = DateOnly.ParseExact(todayDate, "yyyy-MM-dd", CultureInfo.InvariantCulture);
        var calorieDays = new List<CalorieDayDto>(14);
        for (var offset = 13; offset >= 0; offset--)
        {
            var d = end.AddDays(-offset).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var dayConfirmed = entries.Where(e => e.OccurredDate == d && e.Status == EntryStatuses.Confirmed).ToList();
            var intake = dayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Sum(e => TryGetInt(e.Payload, "kcal"));
            var burn = dayConfirmed.Where(e => e.Kind == EntryKinds.Workout).Sum(e => TryGetInt(e.Payload, "active_kcal"));
            calorieDays.Add(new CalorieDayDto(d, intake, burn, profile.DailyCalorieBudget));
        }

        // Today's summary
        var todayAll = entries.Where(e => e.OccurredDate == todayDate).ToList();
        var todayConfirmed = todayAll.Where(e => e.Status == EntryStatuses.Confirmed).ToList();

        var todayIntake = todayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Sum(e => TryGetInt(e.Payload, "kcal"));
        var todayProtein = Math.Round(todayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Sum(e => TryGetDouble(e.Payload, "protein_g") ?? 0), 1);
        var todayCarbs = Math.Round(todayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Sum(e => TryGetDouble(e.Payload, "carbs_g") ?? 0), 1);
        var todayFat = Math.Round(todayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Sum(e => TryGetDouble(e.Payload, "fat_g") ?? 0), 1);
        var todayBurn = todayConfirmed.Where(e => e.Kind == EntryKinds.Workout).Sum(e => TryGetInt(e.Payload, "active_kcal"));
        var hasHighSodium = todayConfirmed.Where(e => e.Kind == EntryKinds.Meal).Any(e => TryGetBool(e.Payload, "is_high_sodium"));
        var draftCount = todayAll.Count(e => e.Status == EntryStatuses.Draft);

        // Today's budget adapts gently with active burn (target budget + 50% of extra burn or direct remaining = budget - intake)
        var effectiveBudget = profile.DailyCalorieBudget + (int)Math.Round(todayBurn * 0.5);
        var latestWeight = weightPoints.LastOrDefault();

        var todaySummary = new DailySummaryDto(
            Date: todayDate,
            IntakeKcal: todayIntake,
            ProteinG: todayProtein,
            CarbsG: todayCarbs,
            FatG: todayFat,
            WorkoutKcal: todayBurn,
            BudgetKcal: effectiveBudget,
            RemainingKcal: effectiveBudget - todayIntake,
            WeightJin: weightRaw.LastOrDefault(w => w.Date == todayDate).Jin ?? latestWeight?.WeightJin,
            MovingAvg7Jin: latestWeight?.MovingAvg7Jin,
            HasHighSodium: hasHighSodium,
            DraftCount: draftCount);

        return new TrendsResponse(todaySummary, weightPoints, calorieDays);
    }

    public async Task<string> BuildDynamicContextSnapshotAsync(string todayDate, CancellationToken ct = default)
    {
        var profile = await GetProfileAsync(ct);
        var trends = await GetTrendsAsync(todayDate, 14, ct);
        var recentEntries = await GetEntriesAsync(limit: 12, ct: ct);

        var yesterday = DateOnly.ParseExact(todayDate, "yyyy-MM-dd", CultureInfo.InvariantCulture)
            .AddDays(-1)
            .ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

        var yesterdayEntries = recentEntries.Where(e => e.OccurredDate == yesterday && e.Status == EntryStatuses.Confirmed).ToList();
        var yesterdayHighSodium = yesterdayEntries.Any(e => e.Kind == EntryKinds.Meal && TryGetBool(e.Payload, "is_high_sodium"));
        var yesterdayWorkout = yesterdayEntries.Where(e => e.Kind == EntryKinds.Workout).Select(e => e.Summary).ToList();

        var sb = new StringBuilder();
        sb.AppendLine($"[用户画像] {profile.Gender}, {profile.Age}岁, {profile.HeightCm}cm, BMR {profile.BmrKcal} kcal, 久坐TDEE ~{profile.SedentaryTdeeKcal} kcal, 目标体重 {profile.TargetWeightJin} 斤, 基础日摄入预算 {profile.DailyCalorieBudget} kcal。偏好: {profile.Preferences}");
        sb.AppendLine($"[今日进度 {todayDate}] 已确认摄入 {trends.Today.IntakeKcal} kcal (蛋白 {trends.Today.ProteinG}g), 运动消耗 {trends.Today.WorkoutKcal} kcal, 今日推荐上限 {trends.Today.BudgetKcal} kcal, 剩余额度 {trends.Today.RemainingKcal} kcal, 待确认草稿 {trends.Today.DraftCount} 条。");

        var recentWeights = trends.WeightPoints.TakeLast(5).Select(w => $"{w.Date[5..]}:{w.WeightJin}斤");
        sb.AppendLine($"[近期体重] {string.Join(" -> ", recentWeights)}{(trends.Today.MovingAvg7Jin is not null ? $" (7日均线 {trends.Today.MovingAvg7Jin} 斤)" : "")}");

        if (yesterdayHighSodium || yesterdayWorkout.Count > 0)
        {
            sb.AppendLine($"[昨日恢复提醒] 高钠餐饮={(yesterdayHighSodium ? "是" : "否")}; 昨日运动={(yesterdayWorkout.Count > 0 ? string.Join("、", yesterdayWorkout) : "无")}（若今早体重微涨可能为正常储水）。");
        }

        if (recentEntries.Count > 0)
        {
            sb.AppendLine("[最近日志]");
            foreach (var e in recentEntries.Take(10))
            {
                sb.AppendLine($"- #{e.Id} {e.OccurredDate} [{e.Kind}/{e.Status}] [图:{e.MediaUrls.Count}] {e.Summary} | {Truncate(e.RawText, 60)}");
            }
        }

        var deletedEntries = await GetDeletedEntriesAsync(8, ct);
        if (deletedEntries.Count > 0)
        {
            sb.AppendLine("[回收站（近期误删可恢复）]");
            foreach (var d in deletedEntries)
            {
                sb.AppendLine($"- #{d.Id} {d.OccurredDate} [{d.Kind}] {d.Summary} | {Truncate(d.RawText, 50)}");
            }
        }

        return sb.ToString();
    }

    private async Task<string?> GetSettingAsync(string key, CancellationToken ct)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = "SELECT value FROM settings WHERE key = $key";
        cmd.Parameters.AddWithValue("$key", key);
        var result = await cmd.ExecuteScalarAsync(ct);
        return result as string;
    }

    private async Task SetSettingAsync(string key, string value, CancellationToken ct)
    {
        await using var conn = OpenConnection();
        await using var cmd = conn.CreateCommand();
        cmd.CommandText = """
            INSERT INTO settings (key, value) VALUES ($key, $value)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """;
        cmd.Parameters.AddWithValue("$key", key);
        cmd.Parameters.AddWithValue("$value", value);
        await cmd.ExecuteNonQueryAsync(ct);
    }

    private static EntryDto ReadEntry(SqliteDataReader reader)
    {
        var payloadText = reader.GetString(7);
        JsonElement payload;
        try
        {
            using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(payloadText) ? "{}" : payloadText);
            payload = doc.RootElement.Clone();
        }
        catch
        {
            using var doc = JsonDocument.Parse("{}");
            payload = doc.RootElement.Clone();
        }

        return new EntryDto(
            reader.GetInt64(0),
            reader.GetString(1),
            reader.GetString(2),
            reader.GetString(3),
            reader.GetString(4),
            DeserializeStringList(reader.GetString(5)),
            reader.GetString(6),
            payload,
            reader.GetString(8),
            reader.GetString(9),
            reader.GetString(10));
    }

    private static string NormalizePayloadJson(string kind, JsonElement payload)
    {
        var obj = payload.ValueKind == JsonValueKind.Object
            ? JsonNode.Parse(payload.GetRawText()) as JsonObject ?? new JsonObject()
            : new JsonObject();

        if (kind == EntryKinds.Weight)
        {
            var jin = TryGetDouble(payload, "jin");
            var kg = TryGetDouble(payload, "kg");
            if (jin is null && kg is > 0)
            {
                jin = Math.Round(kg.Value * 2.0, 2);
                obj["jin"] = jin.Value;
            }
            else if (jin is > 0 && kg is null)
            {
                obj["kg"] = Math.Round(jin.Value / 2.0, 2);
            }
        }

        return obj.ToJsonString();
    }

    private static void ScaleIntField(JsonObject obj, string key, double factor)
    {
        if (obj[key] is JsonValue val && val.TryGetValue<double>(out var num))
        {
            obj[key] = (int)Math.Round(num * factor);
        }
    }

    private static void ScaleDoubleField(JsonObject obj, string key, double factor)
    {
        if (obj[key] is JsonValue val && val.TryGetValue<double>(out var num))
        {
            obj[key] = Math.Round(num * factor, 1);
        }
    }

    private static int TryGetInt(JsonElement el, string prop)
    {
        if (el.ValueKind != JsonValueKind.Object || !el.TryGetProperty(prop, out var val)) return 0;
        if (val.ValueKind == JsonValueKind.Number && val.TryGetDouble(out var d)) return (int)Math.Round(d);
        return 0;
    }

    private static double? TryGetDouble(JsonElement el, string prop)
    {
        if (el.ValueKind != JsonValueKind.Object || !el.TryGetProperty(prop, out var val)) return null;
        if (val.ValueKind == JsonValueKind.Number && val.TryGetDouble(out var d)) return d;
        return null;
    }

    private static bool TryGetBool(JsonElement el, string prop)
    {
        if (el.ValueKind != JsonValueKind.Object || !el.TryGetProperty(prop, out var val)) return false;
        return val.ValueKind == JsonValueKind.True;
    }

    private static List<string> DeserializeStringList(string json)
    {
        try { return JsonSerializer.Deserialize<List<string>>(json, JsonOpts) ?? []; }
        catch { return []; }
    }

    private static List<long> DeserializeLongList(string json)
    {
        try { return JsonSerializer.Deserialize<List<long>>(json, JsonOpts) ?? []; }
        catch { return []; }
    }

    private static string FirstNonEmpty(params string?[] candidates)
        => candidates.FirstOrDefault(s => !string.IsNullOrWhiteSpace(s))?.Trim() ?? "";

    private static string Truncate(string? text, int max)
    {
        if (string.IsNullOrWhiteSpace(text)) return "";
        var clean = text.ReplaceLineEndings(" ").Trim();
        return clean.Length <= max ? clean : clean[..max] + "…";
    }

    private static string NormalizeEndpointKey(string? url)
        => (url ?? "").Trim().TrimEnd('/').ToLowerInvariant();

    private sealed record AiStoredConfig(
        string? BaseUrl = null,
        string? ApiKey = null,
        string? Model = null,
        string? VisionBaseUrl = null,
        string? VisionApiKey = null,
        string? VisionModel = null,
        Dictionary<string, string>? ProviderKeys = null);
}

public sealed record AiRuntimeConfig(
    string BaseUrl,
    string ApiKey,
    string Model,
    string VisionBaseUrl,
    string VisionApiKey,
    string VisionModel,
    string PrimarySource = "none",
    string VisionSource = "none",
    bool HasDbOverride = false,
    Dictionary<string, string>? SavedKeysMasked = null)
{
    public bool HasPrimaryKey => !string.IsNullOrWhiteSpace(ApiKey);
    public bool HasVisionOverride => !string.IsNullOrWhiteSpace(VisionModel);

    public (string BaseUrl, string ApiKey, string Model) ResolveRoute(bool hasImages)
    {
        if (hasImages && HasVisionOverride)
        {
            return (
                string.IsNullOrWhiteSpace(VisionBaseUrl) ? BaseUrl : VisionBaseUrl,
                string.IsNullOrWhiteSpace(VisionApiKey) ? ApiKey : VisionApiKey,
                string.IsNullOrWhiteSpace(VisionModel) ? Model : VisionModel
            );
        }
        return (BaseUrl, ApiKey, Model);
    }

    public AiConfigView ToView() => new(
        BaseUrl: BaseUrl,
        ApiKeyMasked: MaskKey(ApiKey),
        HasApiKey: !string.IsNullOrWhiteSpace(ApiKey),
        Model: Model,
        VisionBaseUrl: VisionBaseUrl,
        VisionApiKeyMasked: MaskKey(VisionApiKey),
        HasVisionApiKey: !string.IsNullOrWhiteSpace(VisionApiKey),
        VisionModel: VisionModel,
        PrimarySource: PrimarySource,
        VisionSource: VisionSource,
        HasDbOverride: HasDbOverride,
        SavedKeysMasked: SavedKeysMasked);

    public static string MaskKey(string key)
    {
        if (string.IsNullOrWhiteSpace(key)) return "";
        if (key.Length <= 8) return "****";
        return $"{key[..4]}****{key[^4..]}";
    }
}
