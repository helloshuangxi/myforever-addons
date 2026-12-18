using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace MyForeverManager.Core;

public static class ManagerVersion
{
    public const string Current = "0.10.0";
}

public record AddonDefinition(
    string Id,
    string DisplayName,
    string Description,
    string ManifestUrl,
    bool RequiresKey = false,
    string? KeyVerifyUrl = null,
    string? KeyDownloadUrl = null);

public static class AddonCatalog
{
    public static IReadOnlyList<AddonDefinition> All { get; } = new[]
    {
        new AddonDefinition("MyForeverChat", "微信式聊天", "把私聊、频道和社区群聊整理在熟悉的聊天窗口里。", "https://afabiaoge.xyz/latest.json"),
        new AddonDefinition("MyForeverProfessions", "商业技能助手", "查看专业进度、材料缺口与训练师，调整采集提示。", "https://afabiaoge.xyz/professions/latest.json"),
        new AddonDefinition("MyForeverNavigator", "世界向导", "查找声望军需官、材料商人与特殊 NPC，收藏地点并查看地图方向。", "https://afabiaoge.xyz/navigator/latest.json"),
        new AddonDefinition("MyForeverTargets", "目标选择", "集中查看友方、敌方及敌人的目标，显示血量与自身相关效果。", "https://afabiaoge.xyz/targets/latest.json"),
        new AddonDefinition("MyForeverBGDefender", "战场防御者", "在阿拉希和战歌查看附近敌方人数，点击数字、求援或安全向本方副本频道报点。", "https://afabiaoge.xyz/bgdefender/latest.json"),
        new AddonDefinition(
            "MyForeverOneKey",
            "一键输出（骑士专版）",
            "支持惩戒骑 / 防骑分段循环与回响三点监控，输入 Key 解锁下载与自动更新。",
            "https://afabiaoge.xyz/api/onekey/latest",
            RequiresKey: true,
            KeyVerifyUrl: "https://afabiaoge.xyz/api/onekey/verify",
            KeyDownloadUrl: "https://afabiaoge.xyz/api/onekey/download")
    };

    public static AddonDefinition Require(AddonDefinition addon) =>
        All.FirstOrDefault(x => x == addon) ?? throw new InvalidDataException("不支持的插件或更新来源。");
}

public sealed class ManagerSettings
{
    public string GameDirectory { get; set; } = "";
    public bool AutoUpdate { get; set; } = true;
    public bool AutoUpdateManager { get; set; } = true;
    public List<string> ManagedAddons { get; set; } = [];
    public string DeviceId { get; set; } = "";
    public Dictionary<string, string> AddonKeys { get; set; } = new(StringComparer.Ordinal);

    public string EnsureDeviceId()
    {
        if (string.IsNullOrWhiteSpace(DeviceId) || !Regex.IsMatch(DeviceId, @"^[A-Za-z0-9._-]{8,64}$", RegexOptions.CultureInvariant))
            DeviceId = "mgr-" + Guid.NewGuid().ToString("N");
        return DeviceId;
    }

    public string? GetAddonKey(string addonId) =>
        AddonKeys is not null && AddonKeys.TryGetValue(addonId, out var key) && !string.IsNullOrWhiteSpace(key)
            ? NormalizeKey(key)
            : null;

    public static string NormalizeKey(string value) => Regex.Replace(value ?? "", @"\s+", "").ToUpperInvariant();

    public static string MaskKey(string key)
    {
        var normalized = NormalizeKey(key);
        var parts = normalized.Split('-');
        if (parts.Length >= 3)
            return parts[0] + "-" + string.Join("-", parts.Skip(1).Take(parts.Length - 2).Select(_ => "****")) + "-" + parts[^1];
        return normalized.Length > 7 ? normalized[..3] + "****" + normalized[^4..] : "****";
    }
}

public sealed class SettingsStore
{
    public string DirectoryPath { get; }
    public SettingsStore(string? directory = null) => DirectoryPath = PathSafety.Normalize(directory ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MyForeverManager"));
    public ManagerSettings Load()
    {
        var file = Path.Combine(DirectoryPath, "settings.json");
        if (!File.Exists(file))
        {
            var fresh = new ManagerSettings();
            fresh.EnsureDeviceId();
            return fresh;
        }
        try
        {
            var value = JsonSerializer.Deserialize<ManagerSettings>(File.ReadAllText(file)) ?? new();
            value.GameDirectory ??= "";
            value.ManagedAddons = (value.ManagedAddons ?? []).Where(id => AddonCatalog.All.Any(a => a.Id == id)).Distinct().ToList();
            value.AddonKeys = (value.AddonKeys ?? new Dictionary<string, string>(StringComparer.Ordinal))
                .Where(kv => AddonCatalog.All.Any(a => a.Id == kv.Key) && !string.IsNullOrWhiteSpace(kv.Value))
                .ToDictionary(kv => kv.Key, kv => ManagerSettings.NormalizeKey(kv.Value), StringComparer.Ordinal);
            value.EnsureDeviceId();
            return value;
        }
        catch (JsonException) { throw new InvalidDataException("设置文件无法读取，请重新选择游戏目录。原文件保留在 " + file); }
    }
    public void Save(ManagerSettings settings)
    {
        settings.EnsureDeviceId();
        PathSafety.AssertNoLinks(DirectoryPath);
        Directory.CreateDirectory(DirectoryPath);
        var file = Path.Combine(DirectoryPath, "settings.json");
        PathSafety.AssertNoLinks(file);
        var temp = Path.Combine(DirectoryPath, "settings-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            File.WriteAllText(temp, JsonSerializer.Serialize(settings, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(temp, file, true);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }
}

public sealed class AddonKeyInfo
{
    [JsonPropertyName("key_masked")] public string KeyMasked { get; set; } = "";
    [JsonPropertyName("tier")] public string Tier { get; set; } = "";
    [JsonPropertyName("bound_devices")] public int BoundDevices { get; set; }
    [JsonPropertyName("max_devices")] public int MaxDevices { get; set; }
    [JsonPropertyName("expires_at")] public string? ExpiresAt { get; set; }
}

public sealed class KeyLatestEnvelope
{
    [JsonPropertyName("requires_key")] public bool RequiresKey { get; set; }
    [JsonPropertyName("release")] public ReleaseManifest? Release { get; set; }
}

public sealed class KeyVerifyEnvelope
{
    [JsonPropertyName("ok")] public bool Ok { get; set; }
    [JsonPropertyName("key_info")] public AddonKeyInfo? KeyInfo { get; set; }
    [JsonPropertyName("release")] public ReleaseManifest? Release { get; set; }
}

public sealed class ApiErrorEnvelope
{
    [JsonPropertyName("error")] public ApiErrorDetail? Error { get; set; }
}

public sealed class ApiErrorDetail
{
    [JsonPropertyName("code")] public string Code { get; set; } = "";
    [JsonPropertyName("message")] public string Message { get; set; } = "";
}

public sealed class ReleaseManifest
{
    [JsonPropertyName("schema_version")] public int SchemaVersion { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("version")] public string Version { get; set; } = "";
    [JsonPropertyName("channel")] public string Channel { get; set; } = "";
    [JsonPropertyName("published_at")] public string PublishedAt { get; set; } = "";
    [JsonPropertyName("changes")] public List<string> Changes { get; set; } = [];
    [JsonPropertyName("validation")] public List<string> Validation { get; set; } = [];
    [JsonPropertyName("compatibility")] public ReleaseCompatibility Compatibility { get; set; } = new();
    [JsonPropertyName("download")] public ReleaseDownload Download { get; set; } = new();
}
public sealed class ReleaseCompatibility
{
    [JsonPropertyName("product")] public string Product { get; set; } = "";
    [JsonPropertyName("client")] public string Client { get; set; } = "";
    [JsonPropertyName("interface")] public int Interface { get; set; }
}
public sealed class ReleaseDownload
{
    [JsonPropertyName("url")] public string Url { get; set; } = "";
    [JsonPropertyName("filename")] public string Filename { get; set; } = "";
    [JsonPropertyName("size_bytes")] public long SizeBytes { get; set; }
    [JsonPropertyName("sha256")] public string Sha256 { get; set; } = "";
}
public record AddonStatus(
    AddonDefinition Addon,
    string? InstalledVersion,
    ReleaseManifest? Latest,
    string? Error,
    bool IsKeyUnlocked = true,
    AddonKeyInfo? KeyInfo = null)
{
    public bool NeedsKey => Addon.RequiresKey && !IsKeyUnlocked;
    public bool CanInstall => Error is null && Latest is not null && !NeedsKey && (InstalledVersion is null || Versions.Compare(Latest.Version, InstalledVersion) > 0);
}
public static class Versions
{
    public static Version Parse(string version)
    {
        if (string.IsNullOrWhiteSpace(version) || !Regex.IsMatch(version, @"^\d{1,8}\.\d{1,8}\.\d{1,8}(?:\.\d{1,8})?$", RegexOptions.CultureInvariant) || !Version.TryParse(version, out var result))
            throw new InvalidDataException("无法识别插件版本号：" + version);
        return new Version(result.Major, result.Minor, result.Build, Math.Max(result.Revision, 0));
    }
    public static int Compare(string left, string right) => Parse(left).CompareTo(Parse(right));
}
