using System.Text.RegularExpressions;

namespace Delta.Api.Services;

public sealed class MediaStore
{
    private static readonly Regex DataUrlRegex = new(
        @"^data:(?<mime>image/[a-zA-Z0-9.+-]+);base64,(?<data>.+)$",
        RegexOptions.Compiled | RegexOptions.Singleline);

    private readonly string _uploadsRoot;

    public MediaStore(string dataDir)
    {
        _uploadsRoot = Path.Combine(dataDir, "uploads");
        Directory.CreateDirectory(_uploadsRoot);
    }

    public string UploadsRoot => _uploadsRoot;

    public async Task<List<string>> SaveDataUrlsAsync(IEnumerable<string>? dataUrls, CancellationToken ct = default)
    {
        var saved = new List<string>();
        if (dataUrls is null) return saved;

        var monthFolder = DateTime.Now.ToString("yyyyMM");
        var targetDir = Path.Combine(_uploadsRoot, monthFolder);
        Directory.CreateDirectory(targetDir);

        foreach (var raw in dataUrls.Take(9))
        {
            if (string.IsNullOrWhiteSpace(raw)) continue;
            var match = DataUrlRegex.Match(raw.Trim());
            if (!match.Success) continue;

            var mime = match.Groups["mime"].Value.ToLowerInvariant();
            var ext = mime switch
            {
                "image/png" => ".png",
                "image/webp" => ".webp",
                "image/gif" => ".gif",
                _ => ".jpg"
            };

            byte[] bytes;
            try
            {
                bytes = Convert.FromBase64String(match.Groups["data"].Value);
            }
            catch (FormatException)
            {
                continue;
            }

            if (bytes.Length == 0 || bytes.Length > 10 * 1024 * 1024) continue;

            var fileName = $"{DateTime.Now:yyyyMMdd_HHmmss}_{Guid.NewGuid().ToString("N")[..8]}{ext}";
            var fullPath = Path.Combine(targetDir, fileName);
            await File.WriteAllBytesAsync(fullPath, bytes, ct);
            saved.Add($"/uploads/{monthFolder}/{fileName}");
        }

        return saved;
    }

    public async Task<List<string>> LoadAsDataUrlsAsync(IEnumerable<string> relativeUrls, CancellationToken ct = default)
    {
        var result = new List<string>();
        foreach (var url in relativeUrls)
        {
            if (!url.StartsWith("/uploads/", StringComparison.Ordinal)) continue;
            var relative = url["/uploads/".Length..].Replace('/', Path.DirectorySeparatorChar);
            var fullPath = Path.GetFullPath(Path.Combine(_uploadsRoot, relative));
            if (!fullPath.StartsWith(Path.GetFullPath(_uploadsRoot), StringComparison.OrdinalIgnoreCase)) continue;
            if (!File.Exists(fullPath)) continue;

            var bytes = await File.ReadAllBytesAsync(fullPath, ct);
            var ext = Path.GetExtension(fullPath).ToLowerInvariant();
            var mime = ext switch
            {
                ".png" => "image/png",
                ".webp" => "image/webp",
                ".gif" => "image/gif",
                _ => "image/jpeg"
            };
            result.Add($"data:{mime};base64,{Convert.ToBase64String(bytes)}");
        }
        return result;
    }

    /// <summary>
    /// Removes files in uploads/ that are no longer referenced by any entry (including recycle bin) or chat message.
    /// </summary>
    public int CleanupOrphanFiles(IReadOnlySet<string> referencedUrls)
    {
        if (!Directory.Exists(_uploadsRoot)) return 0;

        var deleted = 0;
        foreach (var filePath in Directory.EnumerateFiles(_uploadsRoot, "*", SearchOption.AllDirectories))
        {
            var rel = Path.GetRelativePath(_uploadsRoot, filePath).Replace('\\', '/');
            var url = $"/uploads/{rel}";
            if (referencedUrls.Contains(url)) continue;

            try
            {
                File.Delete(filePath);
                deleted++;
            }
            catch
            {
                // ignore locked/transient files
            }
        }
        return deleted;
    }
}
