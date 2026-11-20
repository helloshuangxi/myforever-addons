using System.Globalization;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using MyForeverManager.Core;

namespace MyForeverManager.Desktop;

/// <summary>Read-only local statistics. Its refresh lifecycle is independent of plugin updates.</summary>
public sealed class BehaviorStatisticsView : UserControl, IDisposable
{
    // Suite palette, direction B "Midnight". Names kept from the light theme.
    private static readonly IBrush Ink = Brush.Parse("#EEF1FF");
    private static readonly IBrush Muted = Brush.Parse("#A3ABCB");
    private static readonly IBrush Blue = Brush.Parse("#7C93FF");
    private static readonly IBrush Line = Brush.Parse("#232B48");
    private static readonly IBrush Soft = Brush.Parse("#1B2242");
    private static readonly IBrush Card = Brush.Parse("#121830");
    private static readonly IBrush OnAccent = Brush.Parse("#0B1030");
    private static readonly IBrush WarnText = Brush.Parse("#F2B35C");
    private static readonly IBrush WarnFill = Brush.Parse("#2A2316");
    private static readonly IBrush Warn = WarnText;
    private static readonly IBrush Positive = Brush.Parse("#70DDB0");
    private static readonly IBrush PositiveFill = Brush.Parse("#102C26");
    private static readonly TimeSpan DayOffset = TimeSpan.FromHours(8);
    private readonly BehaviorDataService service;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(30) };
    private readonly ComboBox character = new() { MinHeight = 42, HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly ComboBox range = new() { MinHeight = 42, HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly Button refresh;
    private readonly TextBlock status = Label("等待读取本机存档…", 13, color: Muted);
    private readonly TextBlock saved = Label("最近写盘 · 尚未读取", 12, color: Muted);
    private readonly TextBlock source = Label("", 12, color: Muted);
    private readonly ProgressBar loading = new() { Height = 3, IsIndeterminate = true, IsVisible = false };
    private readonly StackPanel metricsHost = new() { Spacing = 10 };
    private readonly ComboBox dailyMetric = new() { MinHeight = 36, MinWidth = 130 };
    private readonly StackPanel dailyRows = new() { Spacing = 9 };
    private readonly TextBlock dailyCoverage = Label("", 12, color: Muted);
    private readonly Expander olderDays = new() { HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch };
    private readonly Expander skillDetails = new() { Header = "技能事件明细", HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch };
    private readonly StackPanel notices = new() { Spacing = 7 };
    private readonly StackPanel results = new() { Spacing = 16, IsVisible = false };
    private readonly StackPanel reviewDetails = new() { Spacing = 16 };
    private readonly BehaviorAiSettingsStore aiStore;
    private BehaviorAiSettings aiSettings;
    private readonly CheckBox aiEnabled = new() { Content = "启用 AI 复盘（默认关闭）" };
    private readonly StackPanel aiSettingsPanel = new() { Spacing = 10 };
    private readonly ComboBox aiProvider = new() { MinHeight = 38, HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly TextBox aiEndpoint = new() { MinHeight = 38, Watermark = "https://…/v1" };
    private readonly TextBox aiModel = new() { MinHeight = 38, Watermark = "模型名称" };
    private readonly TextBox aiKey = new() { MinHeight = 38, PasswordChar = '•', Watermark = "API Key（本机模型可留空）" };
    private readonly CheckBox aiRemember = new() { Content = "在本机保存密钥（明文设置文件）" };
    private readonly TextBlock aiPresetNote = Label("", 12, color: Muted);
    private readonly TextBox aiQuestion = new() { MinHeight = 38, MaxLength = BehaviorAiCoach.MaxQuestionLength, Watermark = "想重点问什么？例如：为什么我最近练级变慢了（可选）" };
    private readonly Button aiGenerate;
    private readonly Button aiCancel;
    private readonly TextBox aiPreview = new() { IsReadOnly = true, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MaxHeight = 320, FontFamily = new FontFamily("Consolas, Menlo, monospace"), FontSize = 12 };
    private readonly TextBlock aiStatus = Label("", 12, color: Muted);
    private readonly SelectableTextBlock aiResult = new() { FontSize = 14, Foreground = Ink, TextWrapping = TextWrapping.Wrap, LineHeight = 23 };
    private readonly Border aiResultHost;
    private CancellationTokenSource? aiCancellation;
    private BehaviorAnalysis? currentAnalysis;
    private List<BehaviorCharacter> currentCharacters = [];
    private string aiContext = "";
    private string aiSentPreview = "";
    private bool aiRunning, changingAi;
    private string gameDirectory;
    private BehaviorDashboard? data;
    private CancellationTokenSource? refreshCancellation;
    private bool attached, active, disposed, refreshing, refreshRequested, changingFilters, hasDefaultCharacter;
    private List<BehaviorCharacter> characterOptions = [];

    public BehaviorStatisticsView(BehaviorDataService service, string gameDirectory, BehaviorAiSettingsStore aiStore)
    {
        this.service = service;
        this.gameDirectory = gameDirectory;
        this.aiStore = aiStore;
        aiSettings = aiStore.Load();
        aiGenerate = new Button
        {
            Content = "生成 AI 复盘", MinHeight = 40, Padding = new Thickness(18, 9),
            CornerRadius = new CornerRadius(7), Background = Blue, Foreground = OnAccent, FontWeight = FontWeight.SemiBold
        };
        aiCancel = new Button { Content = "停止", MinHeight = 40, Padding = new Thickness(16, 9), CornerRadius = new CornerRadius(7), IsVisible = false };
        aiResultHost = new Border { Background = Soft, CornerRadius = new CornerRadius(9), Padding = new Thickness(18, 14), Child = aiResult, IsVisible = false };
        refresh = new Button
        {
            Content = "刷新本机数据", MinHeight = 42, Padding = new Thickness(18, 10),
            CornerRadius = new CornerRadius(10), Background = Blue, Foreground = OnAccent,
            FontWeight = FontWeight.SemiBold
        };
        AutomationProperties.SetName(character, "统计角色");
        AutomationProperties.SetName(range, "统计日期范围");
        AutomationProperties.SetName(refresh, "刷新本机行为数据");
        character.ItemsSource = new[] { "全部角色" };
        character.SelectedIndex = 0;
        range.ItemsSource = new[] { "今日", "最近 7 天", "最近 30 天", "全部日期" };
        range.SelectedIndex = 1;
        AutomationProperties.SetName(dailyMetric, "每日记录查看指标");
        dailyMetric.ItemsSource = DailyMetrics.Select(metric => metric.Name).ToArray();
        dailyMetric.SelectedIndex = 0;
        dailyMetric.SelectionChanged += (_, _) => RenderDailyRows();
        olderDays.Expanded += (_, _) => RenderDailyRows();
        results.Children.Add(BuildDaily());
        results.Children.Add(reviewDetails);
        results.Children.Add(skillDetails);
        character.SelectionChanged += (_, _) => { if (!changingFilters) RenderResults(); };
        range.SelectionChanged += (_, _) => RenderResults();
        refresh.Click += async (_, _) => await RefreshAsync();
        timer.Tick += async (_, _) => await RefreshAsync();
        AttachedToVisualTree += (_, _) => { attached = true; UpdatePolling(); };
        DetachedFromVisualTree += (_, _) => { attached = false; UpdatePolling(); };

        var filters = new Grid { ColumnDefinitions = new ColumnDefinitions("3*,2*,Auto"), ColumnSpacing = 14 };
        filters.Children.Add(new StackPanel { Spacing = 6, Children = { Label("角色", 12, true, Muted), character } });
        var dateFilter = new StackPanel { Spacing = 6, Children = { Label("日期范围 · UTC+08:00", 12, true, Muted), range } };
        Grid.SetColumn(dateFilter, 1); filters.Children.Add(dateFilter);
        refresh.VerticalAlignment = VerticalAlignment.Bottom;
        Grid.SetColumn(refresh, 2); filters.Children.Add(refresh);
        var column = new StackPanel { Margin = new Thickness(32, 12, 32, 28), Spacing = 16 };
        column.Children.Add(Label("游戏复盘", 26, true));
        var readInfo = new Expander
        {
            Header = "采集与刷新说明",
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Content = new StackPanel
            {
                Spacing = 6, Children =
                {
                    status, source, Label("脱战后 /reload 或退出角色即可写盘。页面打开时每 30 秒检查一次本机存档。", 12, color: Muted)
                }
            }
        };
        column.Children.Add(Surface(new StackPanel { Spacing = 6, Children = { filters, loading, saved } }, new Thickness(14)));
        column.Children.Add(metricsHost);
        column.Children.Add(results);
        column.Children.Add(notices);
        column.Children.Add(readInfo);
        column.Children.Add(BuildAiPanel());
        column.Children.Add(Label("采集时长包含插件观察到的战斗与非战斗时间；战斗次数按进入战斗计算。施法失败只是事件记录，不代表误操作。", 12, color: Muted));
        Content = new ScrollViewer { Content = column, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        RenderResults();
    }

    public void SetActive(bool value)
    {
        if (disposed || active == value) return;
        active = value;
        UpdatePolling();
    }

    public void SetGameDirectory(string value)
    {
        if (disposed || gameDirectory == value) return;
        gameDirectory = value;
        refreshCancellation?.Cancel();
        data = null;
        saved.Text = "最近写盘 · 尚未读取";
        status.Text = "等待读取本机存档…";
        source.Text = "";
        hasDefaultCharacter = false;
        UpdateCharacters();
        RenderResults();
        if (active && attached) _ = RefreshAsync();
    }

    private void UpdatePolling()
    {
        timer.Stop();
        if (disposed || !active || !attached)
        {
            refreshCancellation?.Cancel();
            return;
        }
        timer.Start();
        _ = RefreshAsync();
    }

    private async Task RefreshAsync()
    {
        if (disposed || !active || !attached) return;
        if (refreshing) { refreshRequested = true; return; }
        refreshing = true;
        refreshRequested = false;
        var cancellation = new CancellationTokenSource();
        refreshCancellation = cancellation;
        var directory = gameDirectory;
        refresh.IsEnabled = false;
        loading.IsVisible = true;
        status.Text = "正在读取并分析本机存档…";
        status.Foreground = Muted;
        try
        {
            var next = await Task.Run(() => service.RefreshAsync(directory, cancellation.Token), cancellation.Token);
            cancellation.Token.ThrowIfCancellationRequested();
            if (disposed || directory != gameDirectory) return;
            data = next;
            UpdateCharacters();
            status.Text = $"已刷新 · {next.RefreshedAt.ToOffset(DayOffset):MM-dd HH:mm:ss} · 仅本机分析";
            saved.Text = next.LatestSavedAt is { } time
                ? $"最近写盘 {time.ToOffset(DayOffset):MM-dd HH:mm}" + (next.IsGameRunning ? "  ·  游戏运行中，脱战后 /reload 写盘" : "")
                : "尚无可读取的写盘记录";
            source.Text = next.CollectorInstalled
                ? $"玩家行为采集插件：v{next.CollectorVersion ?? "未知"} 试用版"
                : "当前目录未检测到玩家行为采集插件。已归档的历史仍可查看。";
            RenderResults();
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested) { }
        catch (Exception)
        {
            currentAnalysis = null;
            currentCharacters = [];
            if (!disposed)
            {
                status.Text = "本机数据暂时无法读取。请检查游戏目录是否可访问，再点击刷新。已显示的历史统计仍然保留。";
                status.Foreground = WarnText;
                saved.Text = "刷新失败 · 当前显示上次读取的记录";
            }
        }
        finally
        {
            if (ReferenceEquals(refreshCancellation, cancellation)) refreshCancellation = null;
            cancellation.Dispose();
            refreshing = false;
            if (!disposed)
            {
                refresh.IsEnabled = true;
                loading.IsVisible = false;
                if (refreshRequested && active && attached) _ = RefreshAsync();
            }
        }
    }

    private void UpdateCharacters()
    {
        var selectedId = character.SelectedIndex > 0 && character.SelectedIndex <= characterOptions.Count
            ? characterOptions[character.SelectedIndex - 1].Id : null;
        characterOptions = data?.Characters ?? [];
        if (!hasDefaultCharacter && characterOptions.Count > 0)
        {
            selectedId = characterOptions.MaxBy(item => item.Days.Count == 0 ? "" : item.Days.Max(day => day.Date), StringComparer.Ordinal)?.Id;
            hasDefaultCharacter = true;
        }
        var labels = new[] { "全部角色" }.Concat(characterOptions.Select(item => item.DisplayName)).ToArray();
        changingFilters = true;
        if (character.ItemsSource is not IEnumerable<string> oldLabels || !oldLabels.SequenceEqual(labels))
            character.ItemsSource = labels;
        character.SelectedIndex = selectedId is null ? 0 : characterOptions.FindIndex(item => item.Id == selectedId) + 1;
        changingFilters = false;
    }

    private void RenderResults()
    {
        if (disposed) return;
        try { RenderResultsCore(); }
        catch (Exception)
        {
            currentAnalysis = null;
            currentCharacters = [];
            metricsHost.Children.Clear();
            results.IsVisible = false;
            metricsHost.Children.Add(Empty("这份记录暂时无法生成统计", "请刷新重读，或切换角色与日期范围后再试。"));
        }
        finally { UpdateAiContext(); UpdateAiState(); }
    }

    private void RenderResultsCore()
    {
        notices.Children.Clear();
        metricsHost.Children.Clear();
        reviewDetails.Children.Clear();
        currentAnalysis = null;
        currentCharacters = [];
        if (data is null)
        {
            results.IsVisible = false;
            metricsHost.Children.Add(Empty("正在准备游戏记录", "首次使用时，加载玩家行为采集插件并正常游戏，退出角色后即可读取。"));
            return;
        }

        var chosen = character.SelectedIndex > 0 && character.SelectedIndex <= characterOptions.Count
            ? new[] { characterOptions[character.SelectedIndex - 1] } : characterOptions.ToArray();
        var today = DateOnly.FromDateTime(DateTimeOffset.UtcNow.ToOffset(DayOffset).DateTime);
        var analysis = BehaviorInsights.Analyze(chosen, today, (BehaviorRange)Math.Max(0, range.SelectedIndex));
        var days = chosen.SelectMany(x => x.Days).Where(x => DateOnly.TryParseExact(x.Date, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var day) && day <= today && (analysis.Start is null || day >= analysis.Start)).ToList();
        RenderNotices(analysis);
        if (data.Characters.Count == 0)
        {
            results.IsVisible = false;
            metricsHost.Children.Add(data.CollectorInstalled
                ? Empty("还没有游戏记录", "在游戏内加载采集插件，正常游戏后输入 /reload 或退出角色写盘。")
                : Empty("还没有游戏记录", "请在游戏目录安装玩家行为采集插件 MyForeverCoach。加载并正常游戏后，退出角色即可写盘。"));
            return;
        }
        if (analysis.Daily.Count == 0)
        {
            results.IsVisible = false;
            metricsHost.Children.Add(Empty("所选日期没有记录", "可切换“全部日期”回看历史。游戏中刚发生的事件将在下次写盘后显示。"));
            return;
        }

        currentAnalysis = analysis;
        currentCharacters = [.. chosen];
        var stats = analysis.Current;
        var span = analysis.Start is { } start
            ? $"  ·  {DateSpan(start, analysis.End)}"
            : $"  ·  {DateSpan(analysis.Daily[^1].Date, analysis.Daily[0].Date)}";
        metricsHost.Children.Add(Heading("这段时间的进展"));
        metricsHost.Children.Add(Label($"{stats.ActiveDays} 天有记录{span}" + (chosen.Length > 1 ? $"  ·  合计 {chosen.Length} 个角色" : ""), 12, color: Muted));
        metricsHost.Children.Add(MetricGrid(
        [
            ("获得经验", Number(stats.XpGained), $"升级 {Number(stats.LevelsGained)} 次"),
            ("交付任务", Number(stats.QuestsTurnedIn), $"接受 {Number(stats.QuestsAccepted)} 个"),
            ("进入战斗", Number(stats.CombatEntries), $"记录死亡 {Number(stats.Deaths)} 次"),
            ("记录时长", Duration(stats.CollectedSeconds), $"战斗中 {Duration(stats.CombatSeconds)}")
        ]));
        if (stats.HasLegacyData || stats.IsPartial)
        {
            var note = stats.HasLegacyData
                ? "含旧版采集片段，时长为估算，累计可能有遗漏。"
                : "部分日期的经验或明细有缺口，数字以已记录的部分为准。";
            metricsHost.Children.Add(Label(note, 12, color: WarnText));
        }

        dailyCoverage.IsVisible = analysis.Start is { } rangeStart && analysis.Daily.Count < analysis.End.DayNumber - rangeStart.DayNumber + 1;
        dailyCoverage.Text = "仅列出有采集记录的日期。";
        RenderDailyRows();
        reviewDetails.Children.Add(BuildInsights(analysis, chosen.Length > 1));
        if (analysis.Comparison is { } comparison)
            reviewDetails.Children.Add(BuildComparison(comparison));
        else if (chosen.Length > 1 && range.SelectedIndex is 1 or 2)
            reviewDetails.Children.Add(Label("选择单个角色可查看周期对照。", 13, color: Muted));
        reviewDetails.Children.Add(BuildEfficiency(analysis));
        reviewDetails.Children.Add(BuildCombat(analysis));
        reviewDetails.Children.Add(BuildZones(analysis));
        reviewDetails.Children.Add(BuildTrend(days));
        skillDetails.Content = BuildSpells(analysis);
        results.IsVisible = true;
    }

    private static Control MetricGrid((string Label, string Value, string Detail)[] metrics)
    {
        var grid = new Grid { ColumnSpacing = 10, RowSpacing = 10 };
        foreach (var metric in metrics)
            grid.Children.Add(Surface(new StackPanel { Spacing = 5, Children =
            {
                Label(metric.Label, 13, true, Muted), Label(metric.Value, 24, true, Blue), Label(metric.Detail, 12, color: Muted)
            } }, new Thickness(14)));
        var columns = 0;
        void Arrange(double width)
        {
            var next = width >= 840 ? 4 : 2;
            if (next == columns) return;
            columns = next;
            grid.ColumnDefinitions = new ColumnDefinitions(next == 4 ? "*,*,*,*" : "*,*");
            grid.RowDefinitions = new RowDefinitions(next == 4 ? "Auto" : "Auto,Auto");
            for (var i = 0; i < grid.Children.Count; i++)
            {
                Grid.SetColumn(grid.Children[i], i % columns);
                Grid.SetRow(grid.Children[i], i / columns);
            }
        }
        Arrange(0);
        grid.SizeChanged += (_, e) => Arrange(e.NewSize.Width);
        return grid;
    }

    private static readonly (string Name, Func<BehaviorPeriodStats, double> Value, Func<BehaviorPeriodStats, string> Display)[] DailyMetrics =
    [
        ("获得经验", stats => stats.XpGained, stats => $"{Number(stats.XpGained)} 经验"),
        ("交付任务", stats => stats.QuestsTurnedIn, stats => $"{Number(stats.QuestsTurnedIn)} 个任务"),
        ("记录时长", stats => stats.CollectedSeconds, stats => Duration(stats.CollectedSeconds)),
        ("进入战斗", stats => stats.CombatEntries, stats => $"{Number(stats.CombatEntries)} 次"),
        ("记录死亡", stats => stats.Deaths, stats => $"{Number(stats.Deaths)} 次")
    ];

    private Control BuildDaily()
    {
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 12 };
        var heading = Heading("每日记录");
        heading.VerticalAlignment = VerticalAlignment.Center;
        header.Children.Add(heading);
        Grid.SetColumn(dailyMetric, 1);
        header.Children.Add(dailyMetric);
        return Surface(new StackPanel { Spacing = 12, Children = { header, dailyCoverage, dailyRows, olderDays } }, new Thickness(16));
    }

    private void RenderDailyRows()
    {
        if (currentAnalysis is not { Daily.Count: > 0 } analysis) return;
        dailyRows.Children.Clear();
        var metric = DailyMetrics[Math.Max(0, dailyMetric.SelectedIndex)];
        var max = Math.Max(1, analysis.Daily.Max(day => metric.Value(day.Stats)));
        var dateFormat = analysis.Daily[^1].Date.Year == analysis.Daily[0].Date.Year ? "MM-dd" : "yy-MM-dd";
        var more = new StackPanel { Spacing = 9 };
        const int PreviewDays = 7;
        var visibleDays = olderDays.IsExpanded ? analysis.Daily.Count : Math.Min(analysis.Daily.Count, PreviewDays);
        for (var i = 0; i < visibleDays; i++)
        {
            var day = analysis.Daily[i];
            var date = day.Date.ToString(dateFormat, CultureInfo.InvariantCulture);
            var quality = day.Stats.HasLegacyData ? "  旧版片段" : day.Stats.IsPartial ? "  有缺口" : "";
            if (day.Date == analysis.End) date += "  今天";
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("150,*,132"), ColumnSpacing = 12 };
            row.Children.Add(Label(date + quality, 12, true, quality.Length > 0 ? WarnText : Ink));
            Grid.SetColumn(AddBar(row, metric.Value(day.Stats), max, $"{date} {metric.Name} {metric.Display(day.Stats)}"), 1);
            Grid.SetColumn(AddValue(row, metric.Display(day.Stats)), 2);
            (i < PreviewDays ? dailyRows : more).Children.Add(row);
        }
        var remaining = analysis.Daily.Count - PreviewDays;
        olderDays.IsVisible = remaining > 0;
        olderDays.Header = $"更早的 {remaining} 天";
        olderDays.Content = more;
    }

    private static Control BuildComparison(BehaviorComparison comparison)
    {
        var panel = Section("与上一个周期对照", $"最近两个已结束的 {comparison.Length} 日段，日期均采用 UTC+08:00。");
        var current = comparison.Current;
        var previous = comparison.Previous;
        var columns = new (string Label, string Left, string Right)[]
        {
            ("", DateSpan(comparison.CurrentStart, comparison.CurrentStart.AddDays(comparison.Length - 1)),
                DateSpan(comparison.PreviousStart, comparison.PreviousStart.AddDays(comparison.Length - 1))),
            ("记录覆盖", Coverage(current, comparison.Length), Coverage(previous, comparison.Length)),
            ("获得经验", Observed(current, stats => stats.XpGained), Observed(previous, stats => stats.XpGained)),
            ("交付任务", Observed(current, stats => stats.QuestsTurnedIn), Observed(previous, stats => stats.QuestsTurnedIn))
        };
        foreach (var values in columns) panel.Children.Add(ComparisonRow(values.Label, values.Left, values.Right));
        if (comparison.CanCompareRates)
        {
            panel.Children.Add(ComparisonRow("每小时交付任务", QuestRate(current), QuestRate(previous)));
            if (current.XpPerHour is { } xp && previous.XpPerHour is { } oldXp)
                panel.Children.Add(ComparisonRow("每小时获得经验", Number(xp), Number(oldXp)));
            panel.Children.Add(Label("每小时数据按记录时长折算，含战斗和非战斗时间。两段均有经验时显示经验速率。", 12, color: Muted));
        }
        else
        {
            var reason = current.HasLegacyData || current.IsPartial || previous.HasLegacyData || previous.IsPartial
                ? "有旧版片段或记录缺口，先对照已记录的总数和覆盖天数。"
                : "两段均需至少 2 天有记录且各累计满 1 小时，才显示每小时数据。";
            panel.Children.Add(Label(reason, 12, color: Muted));
        }
        return Surface(panel);

        static string Coverage(BehaviorPeriodStats stats, int length) => $"{stats.ActiveDays}/{length} 天 · {Duration(stats.CollectedSeconds)}";
        static string Observed(BehaviorPeriodStats stats, Func<BehaviorPeriodStats, long> value) => stats.ActiveDays > 0 ? Number(value(stats)) : "无记录";
        static string QuestRate(BehaviorPeriodStats stats) => BehaviorInsights.OneDecimal(stats.QuestsTurnedIn / (stats.CollectedSeconds / 3600));
    }

    private static Control ComparisonRow(string label, string current, string previous)
    {
        var row = new Grid { ColumnDefinitions = new ColumnDefinitions("1.1*,*,*"), ColumnSpacing = 12 };
        row.Children.Add(Label(label, 13, true));
        Grid.SetColumn(AddValue(row, current, Ink), 1);
        Grid.SetColumn(AddValue(row, previous), 2);
        return row;
    }

    private static Control BuildCombat(BehaviorAnalysis analysis)
    {
        var stats = analysis.Current;
        var panel = Section("战斗回看", $"战斗中 {Duration(stats.CombatSeconds)}  ·  非战斗 {Duration(stats.NonCombatSeconds)}" +
            (stats.UnknownCombatSeconds > 0 ? $"  ·  状态未识别 {Duration(stats.UnknownCombatSeconds)}" : ""));
        var deaths = analysis.Daily.Where(day => day.Stats.Deaths > 0).ToList();
        if (deaths.Count == 0)
        {
            panel.Children.Add(Label("这段时间无死亡记录。", 13, color: Muted));
        }
        else
        {
            var days = string.Join("　", deaths.Take(3).Select(day => $"{day.Date:MM-dd} · {Number(day.Stats.Deaths)} 次"));
            panel.Children.Add(Label("最近的死亡记录  " + days, 13));
            if (deaths.Count > 3) panel.Children.Add(Label("在「每日记录」选择「记录死亡」可查看其余日期。", 12, color: Muted));
            var zones = analysis.Zones.Where(zone => zone.Deaths > 0).OrderByDescending(zone => zone.Deaths).Take(3).ToList();
            if (zones.Count > 0)
                panel.Children.Add(Label("有地点记录  " + string.Join("　", zones.Select(zone => $"{zone.DisplayName} · {Number(zone.Deaths)} 次")), 13));
        }
        return Surface(panel);
    }

    private void RenderNotices(BehaviorAnalysis analysis)
    {
        if (data is null) return;
        const string legacyNotice = "包含旧版已保存片段，时长为片段估算、次数可能不完整；不代表全部游戏行为。";
        const string runningNotice = "游戏运行中：这里显示最近写盘的数据。脱战后输入 /reload 或登出，再刷新可更新统计。";
        var messages = data.Notices.Where(x => !string.IsNullOrWhiteSpace(x) && x != legacyNotice && (!data.IsGameRunning || x != runningNotice)).ToList();
        if (analysis.Current.HasLegacyData)
            messages.Add(analysis.Current.IsPartial
                ? "含旧版片段与不完整记录：时长为估算、次数可能遗漏，不能代表全部游戏行为。"
                : "含旧版已保存片段：时长为估算、次数可能不完整，不能代表全部游戏行为。");
        else
        {
            if (data.Notices.Contains(legacyNotice)) messages.Add("历史归档含旧版片段：时长为估算、次数可能不完整，不能代表全部游戏行为。");
            if (analysis.Current.IsPartial) messages.Add("当前范围记录不完整，部分行为或时长可能未被采集。");
        }
        if (analysis.HasDroppedDetails)
            messages.Add("部分原始事件明细已达容量上限；新版日累计继续统计。");
        if (data.LatestSavedAt is { } latestSave && DateTimeOffset.UtcNow - latestSave > TimeSpan.FromDays(1))
            messages.Add("最近写盘已超过 24 小时，当前显示历史记录。请在游戏写盘后刷新。");
        var unique = messages.Distinct().ToList();
        if (unique.Count == 0) return;
        var details = new StackPanel { Spacing = 8 };
        details.Children.Add(Label("记录说明", 13, true, WarnText));
        foreach (var message in unique) details.Children.Add(Label("• " + message, 12, color: WarnText));
        notices.Children.Add(new Border
        {
            Padding = new Thickness(18, 14), CornerRadius = new CornerRadius(9),
            Background = WarnFill, Child = details
        });
    }

    private static Control BuildInsights(BehaviorAnalysis analysis, bool mixedCharacters)
    {
        var description = "根据本机统计自动生成，只在样本足够时给出判断；每条都附上所依据的数字。" + (mixedCharacters ? "当前为多个角色合并，选择单个角色可得到更准确的建议。" : "");
        var panel = Section("关键发现", description);
        if (analysis.Insights.Count == 0)
            panel.Children.Add(Label("当前范围没有明显需要注意的地方。继续游戏积累更多记录后，这里会给出对比与建议。", 13, color: Muted));
        foreach (var insight in analysis.Insights)
        {
            var (tag, accent, tint) = insight.Tone switch
            {
                InsightTone.Attention => ("需要注意", WarnText, WarnFill),
                InsightTone.Positive => ("做得好", Positive, PositiveFill),
                _ => ("参考", Blue, Soft)
            };
            var header = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
            header.Children.Add(new Border
            {
                Background = accent, CornerRadius = new CornerRadius(5), Padding = new Thickness(8, 2),
                Child = Label(tag, 12, true, OnAccent), VerticalAlignment = VerticalAlignment.Center
            });
            header.Children.Add(Label(insight.Title + (insight.LowSample ? "（样本较少）" : ""), 15, true));
            var body = new StackPanel { Spacing = 7, Children = { header, Label(insight.Evidence, 13) } };
            if (insight.Suggestion.Length > 0) body.Children.Add(Label("建议：" + insight.Suggestion, 13, color: Muted));
            panel.Children.Add(new Border
            {
                Background = tint, BorderBrush = accent, BorderThickness = new Thickness(4, 0, 0, 0),
                CornerRadius = new CornerRadius(6), Padding = new Thickness(16, 12), Child = body
            });
        }
        return Surface(panel);
    }

    private static Control BuildTrend(List<BehaviorDay> days)
    {
        var daily = days.GroupBy(x => x.Date).OrderByDescending(x => x.Key).Select(x => new
        {
            Date = x.Key, Seconds = x.Sum(d => d.Counts.CollectedSeconds), Combat = x.Sum(d => d.Counts.CombatEntries), Casts = x.Sum(d => d.Counts.CastSuccesses)
        }).ToList();
        var panel = Section("每日趋势", $"{daily.Count} 个有记录的日期 · 按采集时长显示条形，数字为实际统计");
        var max = Math.Max(1, daily.Max(x => x.Seconds));
        foreach (var day in daily)
        {
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("104,*,2*"), ColumnSpacing = 16 };
            row.Children.Add(Label(day.Date, 13, true));
            var bar = new ProgressBar { Minimum = 0, Maximum = max, Value = Math.Max(0, day.Seconds), Height = 7, Foreground = Blue, Background = Soft, VerticalAlignment = VerticalAlignment.Center };
            AutomationProperties.SetName(bar, $"{day.Date} 采集时长 {Duration(day.Seconds)}");
            Grid.SetColumn(bar, 1); row.Children.Add(bar);
            var value = Label($"{Duration(day.Seconds)}  ·  {Number(day.Combat)} 战斗  ·  {Number(day.Casts)} 施法", 12, color: Muted);
            value.TextAlignment = TextAlignment.Right;
            Grid.SetColumn(value, 2); row.Children.Add(value);
            panel.Children.Add(row);
        }
        return Surface(panel);
    }

    private static Control BuildEfficiency(BehaviorAnalysis analysis)
    {
        var now = analysis.Current; var before = analysis.Previous;
        var panel = Section("效率指标", before is null
            ? "样本不足的指标显示为“—”。选择今日、7 天或 30 天时会与上一个同长度周期对比。"
            : $"与{analysis.PreviousLabel}对比 · 样本不足的指标显示为“—”");
        // better: +1 higher is better, -1 lower is better, 0 neutral. Percent rates compare in percentage points.
        var rows = new (string Name, Func<BehaviorPeriodStats, double?> Value, Func<double, string> Format, int Better, bool Points)[]
        {
            ("每小时经验", x => x.XpPerHour, BehaviorInsights.Number, 1, false),
            ("每小时完成任务", x => x.QuestsPerHour, BehaviorInsights.OneDecimal, 1, false),
            ("平均每级用时", x => x.HoursPerLevel, BehaviorInsights.Hours, -1, false),
            ("战斗时间占比", x => x.CombatShare, BehaviorInsights.Percent, 0, true),
            ("平均每场战斗", x => x.AverageCombatSeconds, BehaviorInsights.Seconds, -1, false),
            ("每百场战斗死亡", x => x.DeathsPer100Combats, BehaviorInsights.OneDecimal, -1, false),
            ("施法失败事件率", x => x.CastFailureRate, BehaviorInsights.Percent, -1, true),
            ("施法中断事件率", x => x.CastInterruptRate, BehaviorInsights.Percent, -1, true)
        };
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("2*,*,*,*"), ColumnSpacing = 12 };
        var titles = new[] { "指标", analysis.PeriodLabel, before is null ? "" : analysis.PreviousLabel, before is null ? "" : "变化" };
        for (var i = 0; i < titles.Length; i++) { var t = Label(titles[i], 12, true, Muted); if (i > 0) t.TextAlignment = TextAlignment.Right; Grid.SetColumn(t, i); header.Children.Add(t); }
        panel.Children.Add(header);
        foreach (var row in rows)
        {
            var current = row.Value(now); var previous = before is null ? null : row.Value(before);
            var line = new Grid { ColumnDefinitions = new ColumnDefinitions("2*,*,*,*"), ColumnSpacing = 12 };
            line.Children.Add(Label(row.Name, 13, true));
            var currentText = Label(current is { } c ? row.Format(c) : "—", 13, true, Blue); currentText.TextAlignment = TextAlignment.Right;
            Grid.SetColumn(currentText, 1); line.Children.Add(currentText);
            if (before is not null)
            {
                var previousText = Label(previous is { } p ? row.Format(p) : "—", 13, color: Muted); previousText.TextAlignment = TextAlignment.Right;
                Grid.SetColumn(previousText, 2); line.Children.Add(previousText);
                var (change, tone) = Change(current, previous, row.Better, row.Points);
                var changeText = Label(change, 12, tone != 0, tone > 0 ? Positive : tone < 0 ? WarnText : Muted); changeText.TextAlignment = TextAlignment.Right;
                Grid.SetColumn(changeText, 3); line.Children.Add(changeText);
            }
            panel.Children.Add(line);
        }
        return Surface(panel);
    }

    private static (string Text, int Tone) Change(double? current, double? previous, int better, bool points)
    {
        if (current is not { } c || previous is not { } p) return ("—", 0);
        var delta = points ? (c - p) * 100 : p == 0 ? double.NaN : c / p - 1;
        if (!double.IsFinite(delta)) return ("—", 0);
        var small = points ? Math.Abs(delta) < 1 : Math.Abs(delta) < 0.05;
        if (small) return ("持平", 0);
        var text = points ? (delta > 0 ? "+" : "−") + Math.Abs(delta).ToString("0", CultureInfo.InvariantCulture) + " 个百分点" : BehaviorInsights.Signed(delta);
        var tone = better == 0 ? 0 : Math.Sign(delta) == better ? 1 : -1;
        return (text + (tone > 0 ? " 改善" : tone < 0 ? " 变差" : ""), tone);
    }

    private static Control BuildSpells(BehaviorAnalysis analysis)
    {
        var panel = Section("常用技能", "按施法成功次数排序 · 显示前 12 项 · 失败事件含冷却中重复按键等情况");
        var spells = analysis.Spells.Take(12).ToList();
        if (spells.Count == 0) panel.Children.Add(Label("当前范围没有技能明细。总施法次数仍以上方累计为准。", 13, color: Muted));
        foreach (var spell in spells)
        {
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("*,2*"), ColumnSpacing = 20 };
            row.Children.Add(Label(spell.DisplayName, 14, true));
            var failure = spell.FailureRate is { } rate ? $"（{BehaviorInsights.Percent(rate)}）" : "";
            var detail = Label($"成功 {Number(spell.Successes)}  ·  失败 {Number(spell.Failures)}{failure}  ·  中断 {Number(spell.Interrupted)}", 12, color: Muted);
            detail.TextAlignment = TextAlignment.Right;
            Grid.SetColumn(detail, 1); row.Children.Add(detail); panel.Children.Add(row);
        }
        return Surface(panel);
    }

    private static Control BuildZones(BehaviorAnalysis analysis)
    {
        var panel = Section("区域分布", analysis.ZoneDetailDays > 0
            ? "按停留时长排序 · 显示前 10 项 · 经验效率只用采集器 0.2.1 起完整记录的日期，停留不足 15 分钟不计算"
            : "按停留时长排序 · 显示前 10 项 · 将游戏内采集插件更新到 0.2.1 后，可按区域比较每小时经验和死亡");
        var zones = analysis.Zones.Take(10).ToList();
        if (zones.Count == 0) panel.Children.Add(Label("当前范围没有区域明细。未识别区域的时长不会被编造为某个地点。", 13, color: Muted));
        var max = Math.Max(1, zones.Select(x => x.Seconds).DefaultIfEmpty().Max());
        foreach (var zone in zones)
        {
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*"), ColumnSpacing = 20, RowDefinitions = new RowDefinitions("Auto,Auto"), RowSpacing = 8 };
            row.Children.Add(Label(zone.DisplayName, 14, true));
            var extra = (zone.XpPerHour is { } xph ? $"  ·  每小时 {BehaviorInsights.Number(xph)} 经验" : "")
                + (zone.DetailSeconds > 0 && zone.Deaths > 0 ? $"  ·  死亡 {Number(zone.Deaths)}" : "");
            var detail = Label($"{Duration(zone.Seconds)}  ·  进入 {Number(zone.Visits)} 次{extra}", 12, color: Muted);
            detail.TextAlignment = TextAlignment.Right;
            Grid.SetColumn(detail, 1); row.Children.Add(detail);
            var bar = new ProgressBar { Height = 5, Minimum = 0, Maximum = max, Value = Math.Max(0, zone.Seconds), Foreground = Blue, Background = Soft };
            AutomationProperties.SetName(bar, $"{zone.DisplayName} 停留时长 {Duration(zone.Seconds)}");
            Grid.SetRow(bar, 1); Grid.SetColumnSpan(bar, 2); row.Children.Add(bar); panel.Children.Add(row);
        }
        return Surface(panel);
    }

    private static TextBlock AddValue(Grid row, string text, IBrush? brush = null)
    {
        var label = Label(text, 13, color: brush ?? Muted);
        label.TextAlignment = TextAlignment.Right;
        row.Children.Add(label);
        return label;
    }

    private static ProgressBar AddBar(Grid row, double value, double max, string label)
    {
        var bar = new ProgressBar
        {
            Minimum = 0, Maximum = max, Value = value, Height = 6,
            Foreground = Blue, Background = Soft, VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(bar, label);
        row.Children.Add(bar);
        return bar;
    }

    private static string DateSpan(DateOnly start, DateOnly end) =>
        start == end ? $"{start:yyyy-MM-dd}" :
            start.Year == end.Year ? $"{start:MM-dd} 至 {end:MM-dd}" : $"{start:yyyy-MM-dd} 至 {end:yyyy-MM-dd}";

    private Control BuildAiPanel()
    {
        changingAi = true;
        aiEnabled.IsChecked = aiSettings.Enabled;
        aiProvider.ItemsSource = BehaviorAiPresets.All.Select(p => p.Label).ToArray();
        aiProvider.SelectedIndex = Math.Max(0, BehaviorAiPresets.All.ToList().FindIndex(p => p.Id == aiSettings.Provider));
        aiEndpoint.Text = aiSettings.Endpoint;
        aiModel.Text = aiSettings.Model;
        aiKey.Text = aiSettings.ApiKey;
        aiRemember.IsChecked = aiSettings.RememberKey;
        aiPresetNote.Text = BehaviorAiPresets.Find(aiSettings.Provider).Note;
        changingAi = false;
        AutomationProperties.SetName(aiEnabled, "启用 AI 复盘");
        AutomationProperties.SetName(aiProvider, "模型服务");
        AutomationProperties.SetName(aiEndpoint, "接口地址");
        AutomationProperties.SetName(aiModel, "模型名称");
        AutomationProperties.SetName(aiKey, "API Key");
        AutomationProperties.SetName(aiQuestion, "想重点问的问题");
        AutomationProperties.SetName(aiGenerate, "生成 AI 复盘");

        aiEnabled.Click += (_, _) =>
        {
            if (aiEnabled.IsChecked != true) aiCancellation?.Cancel();
            SaveAi(false);
            UpdateAiState();
        };
        aiProvider.SelectionChanged += (_, _) =>
        {
            if (changingAi || aiProvider.SelectedIndex < 0) return;
            var preset = BehaviorAiPresets.All[Math.Min(aiProvider.SelectedIndex, BehaviorAiPresets.All.Count - 1)];
            aiKey.Text = "";
            aiRemember.IsChecked = false;
            if (preset.Id != "custom") { aiEndpoint.Text = preset.Endpoint; aiModel.Text = preset.Model; }
            aiPresetNote.Text = preset.Note;
        };
        aiQuestion.TextChanged += (_, _) => { UpdateAiContext(); UpdateAiState(); };
        aiRemember.Click += (_, _) => SaveAi(false);
        aiGenerate.Click += async (_, _) => await GenerateAiAsync();
        aiCancel.Click += (_, _) => aiCancellation?.Cancel();
        var save = new Button { Content = "保存设置", MinHeight = 38, Padding = new Thickness(16, 8), CornerRadius = new CornerRadius(7) };
        save.Click += (_, _) => SaveAi(true);

        Control Field(string title, Control input) => new StackPanel { Spacing = 5, Children = { Label(title, 12, true, Muted), input } };
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*"), RowDefinitions = new RowDefinitions("Auto,Auto"), ColumnSpacing = 14, RowSpacing = 10 };
        var cells = new[] { Field("模型服务", aiProvider), Field("接口地址", aiEndpoint), Field("模型名称", aiModel), Field("API Key", aiKey) };
        for (var i = 0; i < cells.Length; i++) { Grid.SetColumn(cells[i], i % 2); Grid.SetRow(cells[i], i / 2); grid.Children.Add(cells[i]); }
        var settingsRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14, Children = { save, aiRemember } };
        aiRemember.VerticalAlignment = VerticalAlignment.Center;
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { aiGenerate, aiCancel } };
        var preview = new Expander
        {
            Header = "发送前预览：这次会发给模型的全部内容", Content = aiPreview, IsExpanded = false,
            HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch
        };
        aiSettingsPanel.Children.Add(grid);
        aiSettingsPanel.Children.Add(aiPresetNote);
        aiSettingsPanel.Children.Add(settingsRow);
        aiSettingsPanel.Children.Add(new Border { Height = 1, Background = Line, Margin = new Thickness(0, 4) });
        aiSettingsPanel.Children.Add(Field("这次想重点问什么", aiQuestion));
        aiSettingsPanel.Children.Add(actions);
        aiSettingsPanel.Children.Add(aiStatus);
        aiSettingsPanel.Children.Add(aiResultHost);
        aiSettingsPanel.Children.Add(preview);
        aiSettingsPanel.Children.Add(Label("AI 内容由你选择的第三方或本机模型生成，可能出错，请以上方统计数字为准；云端模型按服务商规则计费。自动摘要包含汇总数字、职业等级、技能和区域名称，不含角色名、账号、聊天、按键或文件路径。你填写的问题也会发送，请检查预览。", 12, color: Muted));

        var panel = Section("AI 复盘（可选）", "让大模型根据上面的统计像教练一样复盘：指出最值得改进的地方，并给出下次可以怎么做。默认关闭，只在你点击生成时发送。");
        panel.Children.Add(aiEnabled);
        panel.Children.Add(aiSettingsPanel);
        UpdateAiState();
        return Surface(panel);
    }

    private BehaviorAiSettings ReadAiFields()
    {
        var preset = BehaviorAiPresets.All[Math.Clamp(aiProvider.SelectedIndex, 0, BehaviorAiPresets.All.Count - 1)];
        aiSettings = new BehaviorAiSettings
        {
            Enabled = aiEnabled.IsChecked == true, Provider = preset.Id,
            Endpoint = (aiEndpoint.Text ?? "").Trim(), Model = (aiModel.Text ?? "").Trim(),
            ApiKey = (aiKey.Text ?? "").Trim(), RememberKey = aiRemember.IsChecked == true
        };
        return aiSettings;
    }

    private void SaveAi(bool announce)
    {
        try
        {
            aiStore.Save(ReadAiFields());
            if (announce) { aiStatus.Text = aiSettings.RememberKey || aiSettings.ApiKey.Length == 0 ? "设置已保存。" : "设置已保存；密钥只保留到关闭软件。"; aiStatus.Foreground = Muted; }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        { aiStatus.Text = "设置未能保存，请检查软件状态目录权限。本次仍可使用当前填写的内容。"; aiStatus.Foreground = Warn; }
    }

    private void UpdateAiContext()
    {
        var selected = character.SelectedIndex > 0 && character.SelectedIndex <= characterOptions.Count ? characterOptions[character.SelectedIndex - 1].Id : "all";
        var next = selected + "|" + range.SelectedIndex.ToString(CultureInfo.InvariantCulture) + "|" +
            (currentAnalysis is null ? "" : BehaviorAiCoach.BuildSummary(currentAnalysis, currentCharacters, aiQuestion.Text));
        if (next == aiContext) return;
        aiContext = next;
        aiCancellation?.Cancel();
        aiResult.Text = "";
        aiResultHost.IsVisible = false;
        aiStatus.Text = "";
    }

    private void UpdateAiState()
    {
        var enabled = aiEnabled.IsChecked == true;
        aiSettingsPanel.IsVisible = enabled;
        aiGenerate.IsEnabled = enabled && currentAnalysis is not null && !aiRunning;
        foreach (var field in new Control[] { aiProvider, aiEndpoint, aiModel, aiKey, aiRemember, aiQuestion })
            field.IsEnabled = !aiRunning;
        aiCancel.IsVisible = aiRunning;
        const string noData = "当前范围还没有可复盘的统计。";
        if (enabled && currentAnalysis is null && !aiRunning && string.IsNullOrEmpty(aiStatus.Text)) aiStatus.Text = noData;
        else if (currentAnalysis is not null && aiStatus.Text == noData) aiStatus.Text = "";
        UpdateAiPreview();
    }

    private void UpdateAiPreview()
    {
        if (aiEnabled.IsChecked != true) return;
        if (aiRunning) { aiPreview.Text = aiSentPreview; return; }
        aiPreview.Text = currentAnalysis is null
            ? "当前范围没有可发送的统计。"
            : "【固定规则说明】\n" + BehaviorAiCoach.SystemPrompt + "\n\n【统计摘要】\n" + BehaviorAiCoach.BuildSummary(currentAnalysis, currentCharacters, aiQuestion.Text);
    }

    private async Task GenerateAiAsync()
    {
        if (aiRunning || disposed || currentAnalysis is null || aiEnabled.IsChecked != true) return;
        var settings = ReadAiFields();
        var message = BehaviorAiCoach.BuildSummary(currentAnalysis, currentCharacters, aiQuestion.Text);
        aiSentPreview = "【固定规则说明】\n" + BehaviorAiCoach.SystemPrompt + "\n\n【统计摘要】\n" + message;
        var context = aiContext;
        var cancellation = new CancellationTokenSource();
        aiCancellation = cancellation;
        aiRunning = true;
        aiStatus.Text = "正在请求模型，通常需要 10～60 秒…";
        aiStatus.Foreground = Muted;
        UpdateAiState();
        try
        {
            try { aiStore.Save(settings); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            var answer = await BehaviorAiCoach.AskAsync(settings, message, null, cancellation.Token);
            if (disposed || context != aiContext || cancellation.IsCancellationRequested) return;
            aiResult.Text = answer;
            aiResultHost.IsVisible = true;
            aiStatus.Text = $"已生成 · {DateTimeOffset.Now:HH:mm} · {BehaviorAiPresets.Find(settings.Provider).Label} / {settings.Model}。AI 可能出错，请以上方统计数字为准。";
        }
        catch (OperationCanceledException) { if (!disposed && context == aiContext) aiStatus.Text = "已停止。"; }
        catch (BehaviorAiException e) { if (!disposed && context == aiContext) { aiStatus.Text = e.Message; aiStatus.Foreground = Warn; } }
        catch (Exception) { if (!disposed && context == aiContext) { aiStatus.Text = "生成失败，请稍后重试。"; aiStatus.Foreground = Warn; } }
        finally
        {
            if (ReferenceEquals(aiCancellation, cancellation)) aiCancellation = null;
            cancellation.Dispose();
            aiRunning = false;
            if (!disposed) UpdateAiState();
        }
    }

    private static TextBlock Heading(string title)
    {
        var heading = Label(title, 18, true);
        AutomationProperties.SetHeadingLevel(heading, 2);
        return heading;
    }

    private static StackPanel Section(string title, string description) => new()
    {
        Spacing = 16, Children = { new StackPanel { Spacing = 5, Children = { Heading(title), Label(description, 12, color: Muted) } } }
    };

    private static Control Empty(string title, string description) => Surface(new StackPanel
    {
        Spacing = 12, Children = { Label(title, 21, true), Label(description, 14, color: Muted) }
    }, new Thickness(28));

    private static Border Surface(Control content, Thickness? padding = null) => new()
    {
        Background = Card, BorderBrush = Line, BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(16), Padding = padding ?? new Thickness(22), Child = content
    };

    private static TextBlock Label(string text, double size = 14, bool bold = false, IBrush? color = null) => new()
    {
        Text = text, FontSize = size, FontWeight = bold ? FontWeight.SemiBold : FontWeight.Normal,
        Foreground = color ?? Ink, TextWrapping = TextWrapping.Wrap
    };

    private static string Number(long value) => BehaviorInsights.Number(value);
    private static string Number(double value) => BehaviorInsights.Number(value);
    private static string Duration(double seconds) => BehaviorInsights.Duration(seconds);

    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        timer.Stop();
        refreshCancellation?.Cancel();
        aiCancellation?.Cancel();
    }
}
