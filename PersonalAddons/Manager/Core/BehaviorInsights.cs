using System.Globalization;

namespace MyForeverManager.Core;

public enum BehaviorRange { Today, LastSevenDays, LastThirtyDays, All }

public sealed class BehaviorPeriodStats
{
    public int ActiveDays { get; set; }
    public double CollectedSeconds { get; set; }
    public double CombatSeconds { get; set; }
    public double NonCombatSeconds { get; set; }
    public double UnknownCombatSeconds { get; set; }
    public long CombatEntries { get; set; }
    public long CombatsCompleted { get; set; }
    public long Deaths { get; set; }
    public long CastSuccesses { get; set; }
    public long CastFailures { get; set; }
    public long CastInterruptions { get; set; }
    public long QuestsAccepted { get; set; }
    public long QuestsTurnedIn { get; set; }
    public long XpGained { get; set; }
    public long LevelsGained { get; set; }
    public bool HasLegacyData { get; set; }
    public bool IsPartial { get; set; }
    public double? XpPerHour => !HasLegacyData && !IsPartial && CollectedSeconds >= 600 && XpGained > 0
        ? XpGained / (CollectedSeconds / 3600) : null;
}

public sealed class BehaviorSpellStat
{
    public long SpellId { get; set; }
    public string Name { get; set; } = "";
    public long Successes { get; set; }
    public long Failures { get; set; }
    public long Interrupted { get; set; }
    public string DisplayName => Name.Length > 0 ? Name : $"技能 #{SpellId}";
}

public sealed class BehaviorZoneStat
{
    public long MapId { get; set; }
    public string Name { get; set; } = "";
    public double Seconds { get; set; }
    public long Visits { get; set; }
    public bool HasDetail { get; set; }
    public double DetailSeconds { get; set; }
    public long XpGained { get; set; }
    public long Deaths { get; set; }
    public long CombatEntries { get; set; }
    public string DisplayName => Name.Length > 0 ? Name : $"区域 #{MapId}";
}

public sealed record BehaviorDailyReview(DateOnly Date, BehaviorPeriodStats Stats);

public sealed record BehaviorComparison(
    DateOnly CurrentStart, DateOnly PreviousStart, int Length, BehaviorPeriodStats Current, BehaviorPeriodStats Previous)
{
    public bool CanCompareRates => HasSample(Current) && HasSample(Previous);

    private static bool HasSample(BehaviorPeriodStats period) =>
        !period.HasLegacyData && !period.IsPartial && period.ActiveDays >= 2 && period.CollectedSeconds >= 3600;
}

public sealed class BehaviorAnalysis
{
    public required string PeriodLabel { get; init; }
    public required DateOnly End { get; init; }
    public DateOnly? Start { get; init; }
    public required BehaviorPeriodStats Current { get; init; }
    public required List<BehaviorDailyReview> Daily { get; init; }
    public required List<BehaviorSpellStat> Spells { get; init; }
    public required List<BehaviorZoneStat> Zones { get; init; }
    public BehaviorComparison? Comparison { get; init; }
    public bool HasDroppedDetails { get; init; }
    public int ZoneDetailDays { get; init; }
}

public static class BehaviorInsights
{
    public static BehaviorAnalysis Analyze(IReadOnlyList<BehaviorCharacter> characters, DateOnly today, BehaviorRange range)
    {
        var (length, label) = range switch
        {
            BehaviorRange.Today => (1, "今日"),
            BehaviorRange.LastSevenDays => (7, "最近 7 天"),
            BehaviorRange.LastThirtyDays => (30, "最近 30 天"),
            _ => (0, "全部日期")
        };
        DateOnly? start = length > 0 ? today.AddDays(1 - length) : null;
        var days = new List<(DateOnly Date, BehaviorDay Record)>();
        foreach (var day in characters.SelectMany(character => character.Days))
            if (DateOnly.TryParseExact(day.Date, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date) && date <= today)
                days.Add((date, day));

        var selected = days.Where(day => start is null || day.Date >= start).Select(day => day.Record).ToList();
        BehaviorComparison? comparison = null;
        if (characters.Count == 1 && length > 1)
        {
            // The selected totals include today. Comparing two elapsed windows avoids favoring a full day over an in-progress day.
            var currentStart = today.AddDays(-length);
            var previousStart = currentStart.AddDays(-length);
            var current = Summarize(days.Where(day => day.Date >= currentStart && day.Date < today).Select(day => day.Record));
            var previous = Summarize(days.Where(day => day.Date >= previousStart && day.Date < currentStart).Select(day => day.Record));
            comparison = new(currentStart, previousStart, length, current, previous);
        }

        return new()
        {
            PeriodLabel = label, Start = start, End = today, Current = Summarize(selected), Comparison = comparison,
            Daily = selected.GroupBy(day => day.Date, StringComparer.Ordinal).OrderByDescending(group => group.Key, StringComparer.Ordinal)
                .Select(group => new BehaviorDailyReview(DateOnly.ParseExact(group.Key, "yyyy-MM-dd", CultureInfo.InvariantCulture), Summarize(group))).ToList(),
            Spells = SummarizeSpells(selected), Zones = SummarizeZones(selected),
            ZoneDetailDays = selected.Where(day => day.HasZoneDetail).Select(day => day.Date).Distinct(StringComparer.Ordinal).Count(),
            HasDroppedDetails = selected.Any(day => day.DetailDropped > 0)
        };
    }

    private static BehaviorPeriodStats Summarize(IEnumerable<BehaviorDay> days)
    {
        var dates = new HashSet<string>(StringComparer.Ordinal);
        var result = new BehaviorPeriodStats();
        foreach (var day in days)
        {
            dates.Add(day.Date);
            var c = day.Counts;
            result.CollectedSeconds += c.CollectedSeconds; result.CombatSeconds += c.CombatSeconds;
            result.NonCombatSeconds += c.NonCombatSeconds; result.UnknownCombatSeconds += c.UnknownCombatSeconds;
            result.CombatEntries += c.CombatEntries; result.CombatsCompleted += c.CombatsCompleted; result.Deaths += c.Deaths;
            result.CastSuccesses += c.CastSuccesses; result.CastFailures += c.CastFailures; result.CastInterruptions += c.CastInterruptions;
            result.QuestsAccepted += c.QuestsAccepted; result.QuestsTurnedIn += c.QuestsTurnedIn;
            result.XpGained += c.XpGained; result.LevelsGained += c.LevelsGained;
            result.HasLegacyData |= day.HasLegacyData; result.IsPartial |= day.IsPartial;
        }
        result.ActiveDays = dates.Count;
        return result;
    }

    private static List<BehaviorSpellStat> SummarizeSpells(IEnumerable<BehaviorDay> days) =>
        days.SelectMany(day => day.Spells).GroupBy(spell => spell.SpellId).Select(group => new BehaviorSpellStat
        {
            SpellId = group.Key, Name = group.Select(spell => spell.Name).LastOrDefault(name => name.Length > 0) ?? "",
            Successes = group.Sum(spell => spell.Successes), Failures = group.Sum(spell => spell.Failures),
            Interrupted = group.Sum(spell => spell.Interrupted)
        }).OrderByDescending(spell => spell.Successes).ThenByDescending(spell => spell.Failures).ThenBy(spell => spell.SpellId).ToList();

    private static List<BehaviorZoneStat> SummarizeZones(IEnumerable<BehaviorDay> days)
    {
        var stats = new Dictionary<long, BehaviorZoneStat>();
        foreach (var day in days)
            foreach (var zone in day.Zones)
            {
                if (!stats.TryGetValue(zone.MapId, out var stat)) stats[zone.MapId] = stat = new BehaviorZoneStat { MapId = zone.MapId };
                if (zone.Name.Length > 0) stat.Name = zone.Name;
                stat.Seconds += zone.Seconds;
                stat.Visits += zone.Visits;
                if (!day.HasZoneDetail) continue;
                stat.HasDetail = true;
                stat.DetailSeconds += zone.Seconds;
                stat.XpGained += zone.XpGained;
                stat.Deaths += zone.Deaths;
                stat.CombatEntries += zone.CombatEntries;
            }
        return stats.Values.OrderByDescending(zone => zone.Seconds).ThenBy(zone => zone.MapId).ToList();
    }

    public static string Number(double value) => Math.Round(value).ToString("N0", CultureInfo.InvariantCulture);
    public static string Number(long value) => value.ToString("N0", CultureInfo.InvariantCulture);
    public static string OneDecimal(double value) => value.ToString("0.#", CultureInfo.InvariantCulture);

    public static string Duration(double seconds)
    {
        if (!double.IsFinite(seconds) || seconds <= 0) return "0 分钟";
        if (seconds < 60) return $"{(int)seconds} 秒";
        var minutes = (long)(seconds / 60);
        return minutes < 60 ? $"{minutes} 分钟" : minutes % 60 == 0 ? $"{minutes / 60} 小时" : $"{minutes / 60} 小时 {minutes % 60} 分";
    }
}
