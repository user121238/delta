using System.Text.Json;

namespace Delta.Api.Models;

public static class EntryKinds
{
    public const string Meal = "meal";
    public const string Workout = "workout";
    public const string Weight = "weight";
    public const string Note = "note";

    public static readonly HashSet<string> All = [Meal, Workout, Weight, Note];
}

public static class EntryStatuses
{
    public const string Draft = "draft";
    public const string Confirmed = "confirmed";
}

public sealed record EntryDto(
    long Id,
    string OccurredDate,
    string OccurredAt,
    string Kind,
    string RawText,
    List<string> MediaUrls,
    string Summary,
    JsonElement Payload,
    string AiComment,
    string Status,
    string CreatedAt);

public sealed record CreateLogRequest(
    string? RawText,
    string? OccurredDate,
    List<string>? MediaDataUrls,
    bool UseAi = true,
    string? ManualKind = null,
    string? ManualSummary = null,
    JsonElement? ManualPayload = null);

public sealed record CreateLogResponse(
    string Reply,
    List<EntryDto> Entries,
    bool AiUsed,
    string? Warning = null);

public sealed record UpdateEntryRequest(
    string? OccurredDate = null,
    string? OccurredAt = null,
    string? Kind = null,
    string? RawText = null,
    string? Summary = null,
    JsonElement? Payload = null,
    string? AiComment = null,
    string? Status = null,
    List<string>? MediaUrls = null);

public sealed record RecalculateEntryRequest(
    string? Hint = null,
    string? RawText = null);

public sealed record ConfirmDraftsRequest(
    List<long>? Ids = null);

public sealed record ChatRequest(
    string? Message,
    List<string>? MediaDataUrls = null);

public sealed record ChatMessageDto(
    long Id,
    string Role,
    string Content,
    List<string> MediaUrls,
    List<long> LinkedEntryIds,
    string CreatedAt);

public sealed record ChatReplyResponse(
    ChatMessageDto UserMessage,
    ChatMessageDto AssistantMessage,
    List<EntryDto> CreatedEntries);

public sealed record UserProfileDto(
    string Gender,
    int Age,
    double HeightCm,
    int BmrKcal,
    int SedentaryTdeeKcal,
    double TargetWeightJin,
    int DailyCalorieBudget,
    string Preferences);

public sealed record AuthStatusResponse(
    bool PinRequired,
    bool Authenticated);

public sealed record AuthLoginRequest(
    string Pin);

public sealed record AiConfigView(
    string BaseUrl,
    string ApiKeyMasked,
    bool HasApiKey,
    string Model,
    string VisionBaseUrl,
    string VisionApiKeyMasked,
    bool HasVisionApiKey,
    string VisionModel,
    string PrimarySource = "none",
    string VisionSource = "none",
    bool HasDbOverride = false,
    Dictionary<string, string>? SavedKeysMasked = null);

public sealed record AiConfigUpdate(
    string? BaseUrl,
    string? ApiKey,
    string? Model,
    string? VisionBaseUrl,
    string? VisionApiKey,
    string? VisionModel);

public sealed record SettingsViewResponse(
    UserProfileDto Profile,
    AiConfigView Ai);

public sealed record UpdateSettingsRequest(
    UserProfileDto? Profile,
    AiConfigUpdate? Ai);

public sealed record DailySummaryDto(
    string Date,
    int IntakeKcal,
    double ProteinG,
    double CarbsG,
    double FatG,
    int WorkoutKcal,
    int BudgetKcal,
    int RemainingKcal,
    double? WeightJin,
    double? MovingAvg7Jin,
    bool HasHighSodium,
    int DraftCount);

public sealed record WeightPointDto(
    string Date,
    double WeightJin,
    double? MovingAvg7Jin,
    string? Note);

public sealed record CalorieDayDto(
    string Date,
    int IntakeKcal,
    int WorkoutKcal,
    int BudgetKcal);

public sealed record TrendsResponse(
    DailySummaryDto Today,
    List<WeightPointDto> WeightPoints,
    List<CalorieDayDto> CalorieDays);

public sealed record ExportSnapshotDto(
    string ExportedAt,
    UserProfileDto Profile,
    List<EntryDto> Entries,
    List<EntryDto> TrashEntries,
    List<ChatMessageDto> Messages);

public sealed record ImportResultResponse(
    string Mode,
    int ImportedEntries,
    int ImportedTrash,
    int ImportedMessages,
    int ImportedMediaFiles,
    int SkippedDuplicates,
    bool ProfileRestored,
    string? PreImportBackupFile = null);
