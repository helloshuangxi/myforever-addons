using System.Diagnostics;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using MyForeverManager.Core;

namespace MyForeverManager.Desktop;

public sealed partial class MainWindow : Window
{
    // Midnight dark theme palette.
    private static readonly IBrush Ink = Brush.Parse("#EEF1FF");
    private static readonly IBrush Muted = Brush.Parse("#9AA4C6");
    private static readonly IBrush Bg = Brush.Parse("#0A0E19");
    private static readonly IBrush Line = Brush.Parse("#202844");
    private static readonly IBrush Card = Brush.Parse("#121830");
    private static readonly IBrush Raised = Brush.Parse("#1B2242");
    private static readonly IBrush Well = Brush.Parse("#0D1222");
    private static readonly IBrush Accent = Brush.Parse("#7C93FF");
    private static readonly IBrush OnAccent = Brush.Parse("#0B1030");
    private static readonly IBrush Success = Brush.Parse("#7AD9A8");
    private static readonly IBrush Warning = Brush.Parse("#FF9A7A");

    private readonly SettingsStore store;
    private readonly UpdateService service;
    private ManagerSettings settings = new();
    private readonly Dictionary<string, AddonRow> rows = new();
    private readonly HashSet<string> pending = new(StringComparer.Ordinal);
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(60) };
    private readonly List<Control> mutationControls = [];
    private CancellationTokenSource? operationCancellation;
    private DateTimeOffset lastCheck = DateTimeOffset.MinValue;
    private TextBlock statusText = new();
    private TextBlock lastCheckedText = new();
    private ProgressBar progressBar = new();
    private CheckBox automatic = new();
    private bool busy, exitRequested, changingControls, dashboard, dialogOpen;

    public MainWindow(SettingsStore store, string? startupMessage, bool alreadyRunning)
    {
        this.store = store;
        service = new UpdateService(store.DirectoryPath);
        Title = "我的无限";
        Width = 740;
        Height = 610;
        MinWidth = 620;
        MinHeight = 520;
        Background = Bg;
        Foreground = Ink;
        FontSize = 14;
        FontFamily = new FontFamily("PingFang SC, Microsoft YaHei, Noto Sans CJK SC, sans-serif");
        using (var icon = typeof(MainWindow).Assembly.GetManifestResourceStream("Manager.Icon"))
            if (icon is not null) Icon = new WindowIcon(icon);
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Closing += OnClosing;
        Closed += (_, _) => { timer.Stop(); CloseManagerUpdates(); service.Dispose(); operationCancellation?.Dispose(); };

        timer.Tick += async (_, _) =>
        {
            if (!exitRequested && DateTimeOffset.UtcNow - lastManagerAttempt >= TimeSpan.FromMinutes(30))
                await CheckManagerAsync(automatic: true);
            if (busy || dialogOpen || !dashboard || exitRequested) return;
            if (pending.Count > 0 || DateTimeOffset.UtcNow - lastCheck >= TimeSpan.FromMinutes(30))
                await RunAsync(() => CheckAndUpdateAsync(settings.AutoUpdate));
        };

        if (alreadyRunning || startupMessage is not null)
        {
            var close = MakeButton("关闭", () => { Close(); return Task.CompletedTask; }, primary: true);
            Content = new StackPanel
            {
                Margin = new Thickness(32), Spacing = 18,
                Children = { Text("我的无限", 24, true), Text(startupMessage ?? "程序已经在运行。"), close }
            };
            return;
        }

        try { settings = store.Load(); }
        catch (Exception ex) { startupMessage = "原有设置无法读取，请重新选择目录。" + FriendlyError(ex); }
        InitializeManagerUpdates();
        if (string.IsNullOrWhiteSpace(settings.GameDirectory)) ShowSetup(startupMessage);
        else
        {
            try { settings.GameDirectory = GamePaths.Resolve(settings.GameDirectory); ShowDashboard(); }
            catch (Exception ex) { ShowSetup("之前的游戏目录暂时不可用，请重新选择。\n" + FriendlyError(ex)); }
        }

        Opened += async (_, _) =>
        {
            timer.Start();
            _ = CheckManagerAsync(automatic: true);
            if (dashboard) await RunAsync(() => CheckAndUpdateAsync(settings.AutoUpdate));
        };
    }

    private static TextBlock Text(string value, double size = 14, bool bold = false, IBrush? color = null) => new()
    {
        Text = value,
        FontSize = size,
        FontWeight = bold ? FontWeight.SemiBold : FontWeight.Normal,
        Foreground = color ?? Ink,
        TextWrapping = TextWrapping.Wrap
    };

    private static Button MakeButton(string label, Func<Task> action, bool primary = false, bool compact = false)
    {
        var button = new Button
        {
            Content = label,
            Padding = compact ? new Thickness(12, 5) : new Thickness(16, 8),
            MinHeight = compact ? 30 : 36,
            FontSize = compact ? 12 : 13,
            CornerRadius = new CornerRadius(8),
            FontWeight = FontWeight.SemiBold,
            Background = primary ? Accent : Raised,
            Foreground = primary ? OnAccent : Ink,
            BorderBrush = primary ? Accent : Line,
            BorderThickness = new Thickness(1)
        };
        button.Click += async (_, _) => await action();
        return button;
    }

    private static Border Surface(Control child, Thickness? padding = null) => new()
    {
        Background = Card,
        BorderBrush = Line,
        BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(12),
        Padding = padding ?? new Thickness(18, 14),
        Child = child
    };

    private void ShowSetup(string? message = null)
    {
        var canCancel = dashboard;
        dashboard = false;
        mutationControls.Clear();
        rows.Clear();

        var root = new Grid { RowDefinitions = new RowDefinitions("*,Auto"), Margin = new Thickness(24, 22, 24, 16), RowSpacing = 14 };
        var column = new StackPanel { Spacing = 16 };

        var header = new StackPanel { Spacing = 4 };
        header.Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal, Spacing = 10,
            Children =
            {
                Text("我的无限", 22, true),
                new Border
                {
                    Background = Raised, CornerRadius = new CornerRadius(6),
                    Padding = new Thickness(8, 3), VerticalAlignment = VerticalAlignment.Center,
                    Child = Text($"v{ManagerVersion.Current}", 11, true, Muted)
                }
            }
        });
        header.Children.Add(Text("选择国服《魔兽世界：无限》安装目录，勾选需要管理的插件。", 13, false, Muted));
        column.Children.Add(header);

        var panel = new StackPanel { Spacing = 14 };
        panel.Children.Add(Text("游戏目录", 14, true));
        var directory = new TextBox
        {
            Text = settings.GameDirectory,
            Watermark = OperatingSystem.IsWindows() ? @"例如 D:\World of Warcraft" : "例如 /Applications/World of Warcraft",
            MinHeight = 38,
            VerticalContentAlignment = VerticalAlignment.Center,
            HorizontalAlignment = HorizontalAlignment.Stretch
        };
        AutomationProperties.SetName(directory, "魔兽世界安装目录");
        var choose = MakeButton("浏览", async () =>
        {
            try
            {
                var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = "选择魔兽世界安装目录", AllowMultiple = false });
                if (folders.Count > 0) directory.Text = folders[0].TryGetLocalPath();
            }
            catch (Exception ex) { await NoticeAsync("无法打开文件夹选择器", FriendlyError(ex) + "\n也可以直接在输入框填写目录。"); }
        });
        var pathRow = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 8 };
        pathRow.Children.Add(directory); Grid.SetColumn(choose, 1); pathRow.Children.Add(choose);
        panel.Children.Add(pathRow);
        panel.Children.Add(Text("支持选择 World of Warcraft、_forever_、Interface 或 AddOns 文件夹。", 12, false, Muted));

        panel.Children.Add(Text("管理插件", 14, true));
        var selections = new Dictionary<string, CheckBox>();
        var list = new StackPanel { Spacing = 8 };
        foreach (var addon in AddonCatalog.All)
        {
            var defaultChecked = string.IsNullOrEmpty(settings.GameDirectory)
                ? !addon.RequiresKey
                : settings.ManagedAddons.Contains(addon.Id);
            var selected = new CheckBox
            {
                Content = addon.RequiresKey ? addon.DisplayName + " · 需 Key 解锁" : addon.DisplayName,
                IsChecked = defaultChecked,
                FontSize = 14,
                FontWeight = FontWeight.SemiBold
            };
            selections[addon.Id] = selected;
            list.Children.Add(new StackPanel { Spacing = 2, Children = { selected, Text(addon.Description, 12, false, Muted) } });
        }
        panel.Children.Add(list);

        var auto = new CheckBox { Content = "自动下载并更新已勾选插件（游戏中暂缓）", IsChecked = settings.AutoUpdate, FontSize = 13 };
        panel.Children.Add(auto);

        var error = Text(message ?? "", 12, false, Warning);
        error.IsVisible = !string.IsNullOrWhiteSpace(message);
        panel.Children.Add(error);

        var start = MakeButton("保存并开始", async () =>
        {
            try
            {
                var resolved = GamePaths.Resolve(directory.Text?.Trim() ?? "");
                var selectedIds = selections.Where(x => x.Value.IsChecked == true).Select(x => x.Key).ToList();
                if (selectedIds.Count == 0)
                {
                    error.Text = "请至少选择一个插件。";
                    error.IsVisible = true;
                    return;
                }
                var next = new ManagerSettings
                {
                    GameDirectory = resolved,
                    ManagedAddons = selectedIds,
                    AutoUpdate = auto.IsChecked == true,
                    AutoUpdateManager = settings.AutoUpdateManager,
                    DeviceId = settings.EnsureDeviceId(),
                    AddonKeys = new Dictionary<string, string>(settings.AddonKeys, StringComparer.Ordinal)
                };
                store.Save(next);
                settings = next;
                pending.Clear();
                ShowDashboard();
                await RunAsync(() => CheckAndUpdateAsync(settings.AutoUpdate));
            }
            catch (Exception ex)
            {
                error.Text = FriendlyError(ex);
                error.IsVisible = true;
            }
        }, primary: true);

        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { start } };
        if (canCancel)
            actions.Children.Add(MakeButton("取消", async () => { ShowDashboard(); await RunAsync(() => CheckAndUpdateAsync(settings.AutoUpdate)); }));
        panel.Children.Add(actions);

        column.Children.Add(Surface(panel));
        column.Children.Add(Text("仅更新已勾选的插件目录，校验 SHA-256 并保留上一版备份，不改动 WTF 设置。", 12, false, Muted));

        var scroll = new ScrollViewer { Content = column, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        root.Children.Add(scroll);

        var footer = new StackPanel
        {
            Spacing = 10,
            Children = { new Border { Height = 1, Background = Line }, ManagerUpdatesPanel() }
        };
        Grid.SetRow(footer, 1);
        root.Children.Add(footer);
        Content = root;
    }

    private void ShowDashboard()
    {
        dashboard = true;
        rows.Clear();
        mutationControls.Clear();

        var root = new Grid
        {
            RowDefinitions = new RowDefinitions("Auto,*,Auto"),
            Margin = new Thickness(24, 18, 24, 14),
            RowSpacing = 12
        };

        // Top bar: brand + version + website + check updates.
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 12 };
        var brand = new StackPanel
        {
            Orientation = Orientation.Horizontal, Spacing = 10, VerticalAlignment = VerticalAlignment.Center,
            Children =
            {
                Text("我的无限", 20, true),
                new Border
                {
                    Background = Raised, CornerRadius = new CornerRadius(6),
                    Padding = new Thickness(8, 3), VerticalAlignment = VerticalAlignment.Center,
                    Child = Text($"v{ManagerVersion.Current}", 11, true, Muted)
                }
            }
        };
        var website = MakeButton("官网", () => OpenLinkAsync("https://afabiaoge.xyz/manager/"), compact: true);
        var check = MakeButton("检查更新", () => RunAsync(() => CheckAndUpdateAsync(settings.AutoUpdate)), primary: true);
        mutationControls.Add(check);
        var topActions = new StackPanel
        {
            Orientation = Orientation.Horizontal, Spacing = 8, VerticalAlignment = VerticalAlignment.Center,
            Children = { website, check }
        };
        header.Children.Add(brand);
        Grid.SetColumn(topActions, 1);
        header.Children.Add(topActions);
        root.Children.Add(header);

        // Main content: compact directory/auto-update bar + 4 clean addon rows.
        var body = new StackPanel { Spacing = 10 };

        var settingsGrid = new Grid
        {
            RowDefinitions = new RowDefinitions("Auto,Auto"),
            ColumnDefinitions = new ColumnDefinitions("*,Auto"),
            ColumnSpacing = 12,
            RowSpacing = 8
        };
        var directoryText = new TextBlock
        {
            Text = settings.GameDirectory,
            FontSize = 13,
            FontWeight = FontWeight.SemiBold,
            Foreground = Ink,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center
        };
        ToolTip.SetTip(directoryText, GamePaths.AddonsDirectory(settings.GameDirectory));
        var pathInfo = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*"), ColumnSpacing = 8 };
        var pathLabel = Text("游戏目录", 12, false, Muted);
        pathLabel.VerticalAlignment = VerticalAlignment.Center;
        pathInfo.Children.Add(pathLabel);
        Grid.SetColumn(directoryText, 1);
        pathInfo.Children.Add(directoryText);
        var changeDirectory = MakeButton("更换目录", () => { ShowSetup(); return Task.CompletedTask; }, compact: true);
        mutationControls.Add(changeDirectory);

        automatic = new CheckBox { Content = "自动更新已勾选插件", IsChecked = settings.AutoUpdate, FontSize = 13 };
        automatic.IsCheckedChanged += async (_, _) =>
        {
            if (changingControls || busy) return;
            var nextValue = automatic.IsChecked == true;
            var old = settings.AutoUpdate;
            settings.AutoUpdate = nextValue;
            if (!TrySave())
            {
                settings.AutoUpdate = old;
                changingControls = true; automatic.IsChecked = old; changingControls = false;
                return;
            }
            if (!nextValue) { pending.Clear(); SetStatus("已关闭自动更新，可手动下载或更新。"); }
            else await RunAsync(() => CheckAndUpdateAsync(true));
        };
        mutationControls.Add(automatic);

        lastCheckedText = Text("每 30 分钟检查 · 游戏中暂缓", 12, false, Muted);
        lastCheckedText.VerticalAlignment = VerticalAlignment.Center;

        settingsGrid.Children.Add(pathInfo);
        Grid.SetColumn(changeDirectory, 1); settingsGrid.Children.Add(changeDirectory);
        Grid.SetRow(automatic, 1); settingsGrid.Children.Add(automatic);
        Grid.SetRow(lastCheckedText, 1); Grid.SetColumn(lastCheckedText, 1); settingsGrid.Children.Add(lastCheckedText);
        body.Children.Add(Surface(settingsGrid, new Thickness(16, 12)));

        var addonList = new StackPanel { Spacing = 8 };
        foreach (var addon in AddonCatalog.All)
        {
            var row = new AddonRow(addon, this);
            rows.Add(addon.Id, row);
            addonList.Children.Add(row.Surface);
        }
        body.Children.Add(addonList);

        var scroll = new ScrollViewer { Content = body, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        Grid.SetRow(scroll, 1);
        root.Children.Add(scroll);

        // Footer: progress + status + 1-line client self-update strip.
        statusText = Text("正在准备检查插件版本…", 12, false, Muted);
        progressBar = new ProgressBar { Height = 2, IsVisible = false, IsIndeterminate = true };
        var footer = new StackPanel
        {
            Spacing = 8,
            Children =
            {
                progressBar,
                statusText,
                new Border { Height = 1, Background = Line },
                ManagerUpdatesPanel()
            }
        };
        Grid.SetRow(footer, 2);
        root.Children.Add(footer);

        Content = root;
        ApplyEnabledState();
    }

    private async Task RunAsync(Func<Task> action)
    {
        if (busy || exitRequested) return;
        busy = true;
        operationCancellation = new CancellationTokenSource();
        ApplyEnabledState();
        progressBar.IsVisible = true;
        try { await action(); }
        catch (OperationCanceledException) { SetStatus(exitRequested ? "正在安全退出…" : "操作已取消。"); }
        catch (Exception ex) { SetStatus(FriendlyError(ex), true); }
        finally
        {
            busy = false;
            operationCancellation.Dispose(); operationCancellation = null;
            progressBar.IsVisible = false;
            ApplyEnabledState();
            if (exitRequested) Close();
        }
    }

    private CancellationToken Token => operationCancellation?.Token ?? CancellationToken.None;

    private async Task CheckAndUpdateAsync(bool allowAutomatic)
    {
        var failures = 0;
        var updates = 0;
        SetStatus("正在检查最新版本…");
        foreach (var addon in AddonCatalog.All)
        {
            Token.ThrowIfCancellationRequested();
            try
            {
                var key = settings.GetAddonKey(addon.Id);
                var deviceId = settings.EnsureDeviceId();
                var status = await Task.Run(() => service.CheckAsync(addon, settings.GameDirectory, key, deviceId, Token), Token);
                rows[addon.Id].Update(status);
                if (status.Error is not null) { failures++; continue; }
                var managed = settings.ManagedAddons.Contains(addon.Id);
                if (!managed || !status.CanInstall) { pending.Remove(addon.Id); continue; }
                updates++;
                if (allowAutomatic || pending.Contains(addon.Id))
                {
                    if (GameProcesses.IsGameRunning()) { pending.Add(addon.Id); rows[addon.Id].SetNotice("等待游戏退出后安装"); }
                    else
                    {
                        try { await InstallOneAsync(addon, status); }
                        catch (OperationCanceledException) { throw; }
                        catch (Exception ex)
                        {
                            if (GameProcesses.IsGameRunning()) { pending.Add(addon.Id); rows[addon.Id].SetNotice("等待游戏退出后安装"); }
                            else { failures++; pending.Remove(addon.Id); rows[addon.Id].SetNotice(FriendlyError(ex), true); }
                        }
                    }
                }
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception ex) { failures++; rows[addon.Id].SetNotice(FriendlyError(ex), true); }
        }
        lastCheck = DateTimeOffset.UtcNow;
        lastCheckedText.Text = $"上次检查 {DateTime.Now:HH:mm}";
        if (pending.Count > 0) SetStatus($"有 {pending.Count} 个插件等待游戏退出，退出后将自动安装。");
        else if (failures > 0) SetStatus($"{failures} 个插件检查或更新失败，请稍后重试。", true);
        else if (updates > 0 && !allowAutomatic) SetStatus($"发现 {updates} 个可下载或更新的插件。");
        else SetStatus("全部已勾选插件均为最新版本。");
    }

    private async Task InstallOneAsync(AddonDefinition addon, AddonStatus status)
    {
        if (status.Latest is null || !status.CanInstall) return;
        var key = settings.GetAddonKey(addon.Id);
        var deviceId = settings.EnsureDeviceId();
        var reporter = new Progress<string>(message => { SetStatus(message); rows[addon.Id].SetNotice(message); });
        await Task.Run(() => service.InstallAsync(addon, status.Latest, settings.GameDirectory, reporter, Token, key, deviceId), Token);
        pending.Remove(addon.Id);
        rows[addon.Id].Update(await Task.Run(() => service.CheckAsync(addon, settings.GameDirectory, key, deviceId, Token), Token));
        rows[addon.Id].SetNotice("安装完成，启动游戏后生效");
        SetStatus($"{addon.DisplayName} 已更新，启动游戏后生效。");
    }

    private async Task InstallRequestedAsync(AddonRow row)
    {
        if (row.Addon.RequiresKey && string.IsNullOrWhiteSpace(settings.GetAddonKey(row.Addon.Id)))
        {
            await UnlockKeyRequestedAsync(row);
            return;
        }
        await RunAsync(async () =>
        {
            var key = settings.GetAddonKey(row.Addon.Id);
            var deviceId = settings.EnsureDeviceId();
            var status = await Task.Run(() => service.CheckAsync(row.Addon, settings.GameDirectory, key, deviceId, Token), Token);
            row.Update(status);
            if (status.Error is not null) { SetStatus(status.Error, true); return; }
            if (status.NeedsKey) { SetStatus("请先输入激活 Key 解锁该插件。", true); return; }
            if (!status.CanInstall) { SetStatus("当前已是最新版本。"); return; }
            if (GameProcesses.IsGameRunning())
            {
                pending.Add(row.Addon.Id); row.SetNotice("等待游戏退出后安装");
                SetStatus("游戏正在运行，退出游戏后将自动安装。"); return;
            }
            try { await InstallOneAsync(row.Addon, status); }
            catch (Exception) when (!Token.IsCancellationRequested && GameProcesses.IsGameRunning())
            {
                pending.Add(row.Addon.Id); row.SetNotice("等待游戏退出后安装");
                SetStatus("检测到游戏启动，安装已暂缓。退出游戏后继续。");
            }
        });
    }

    private async Task UnlockKeyRequestedAsync(AddonRow row)
    {
        if (busy || !row.Addon.RequiresKey) return;
        var existingKey = settings.GetAddonKey(row.Addon.Id);
        var verifiedSuccessfully = false;

        dialogOpen = true;
        try
        {
            var dialog = new Window
            {
                Title = existingKey is null ? $"解锁 {row.Addon.DisplayName}" : $"管理 {row.Addon.DisplayName} Key",
                Width = 480,
                SizeToContent = SizeToContent.Height,
                CanResize = false,
                WindowStartupLocation = WindowStartupLocation.CenterOwner,
                Background = Bg
            };

            var keyBox = new TextBox
            {
                Text = existingKey ?? "",
                Watermark = "粘贴激活 Key，例如 OK-XXXX-XXXX-XXXX",
                MinHeight = 38,
                VerticalContentAlignment = VerticalAlignment.Center,
                Background = Well,
                BorderBrush = Line,
                Foreground = Ink
            };
            var feedback = Text("", 12, false, Warning);
            feedback.IsVisible = false;

            var subtitle = existingKey is null
                ? "输入从闲鱼获取的激活 Key，验证后立即解锁下载与后续自动更新（支持绑定 2 台设备）。"
                : $"当前已绑定 Key：{ManagerSettings.MaskKey(existingKey)}。你可以输入新 Key 替换，或移除当前 Key。";

            Button? verifyBtn = null;
            Button? cancelBtn = null;
            Button? removeBtn = null;

            verifyBtn = MakeButton("验证并解锁", async () =>
            {
                var input = ManagerSettings.NormalizeKey(keyBox.Text ?? "");
                if (string.IsNullOrWhiteSpace(input))
                {
                    feedback.Text = "请输入激活 Key。";
                    feedback.Foreground = Warning;
                    feedback.IsVisible = true;
                    return;
                }
                verifyBtn!.IsEnabled = false;
                if (cancelBtn is not null) cancelBtn.IsEnabled = false;
                if (removeBtn is not null) removeBtn.IsEnabled = false;
                keyBox.IsEnabled = false;
                feedback.Text = "正在连接官网验证 Key…";
                feedback.Foreground = Muted;
                feedback.IsVisible = true;
                try
                {
                    var deviceId = settings.EnsureDeviceId();
                    var (_, keyInfo) = await Task.Run(() => service.VerifyKeyAsync(row.Addon, input, deviceId));
                    settings.AddonKeys[row.Addon.Id] = input;
                    if (!settings.ManagedAddons.Contains(row.Addon.Id))
                        settings.ManagedAddons.Add(row.Addon.Id);
                    store.Save(settings);
                    row.SyncManagedCheck(true);
                    verifiedSuccessfully = true;
                    SetStatus($"{row.Addon.DisplayName} 已解锁（已绑定 {keyInfo.BoundDevices}/{keyInfo.MaxDevices} 台设备）。");
                    dialog.Close();
                }
                catch (Exception ex)
                {
                    feedback.Text = FriendlyError(ex);
                    feedback.Foreground = Warning;
                    feedback.IsVisible = true;
                    verifyBtn.IsEnabled = true;
                    if (cancelBtn is not null) cancelBtn.IsEnabled = true;
                    if (removeBtn is not null) removeBtn.IsEnabled = true;
                    keyBox.IsEnabled = true;
                }
            }, primary: true);

            cancelBtn = MakeButton("取消", () => { dialog.Close(); return Task.CompletedTask; });

            var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, HorizontalAlignment = HorizontalAlignment.Right };
            if (existingKey is not null)
            {
                removeBtn = MakeButton("移除 Key", () =>
                {
                    settings.AddonKeys.Remove(row.Addon.Id);
                    TrySave();
                    SetStatus($"已移除 {row.Addon.DisplayName} 的本地 Key。");
                    dialog.Close();
                    return Task.CompletedTask;
                });
                buttons.Children.Add(removeBtn);
            }
            buttons.Children.Add(cancelBtn);
            buttons.Children.Add(verifyBtn);

            dialog.Content = new StackPanel
            {
                Margin = new Thickness(24),
                Spacing = 14,
                Children =
                {
                    Text(existingKey is null ? $"输入 Key 解锁 {row.Addon.DisplayName}" : $"{row.Addon.DisplayName} · Key 管理", 18, true),
                    Text(subtitle, 13, false, Muted),
                    keyBox,
                    feedback,
                    buttons
                }
            };
            await dialog.ShowDialog(this);
        }
        finally { dialogOpen = false; }

        if (verifiedSuccessfully)
            await InstallRequestedAsync(row);
        else
            await RunAsync(async () =>
            {
                var key = settings.GetAddonKey(row.Addon.Id);
                var deviceId = settings.EnsureDeviceId();
                var st = await Task.Run(() => service.CheckAsync(row.Addon, settings.GameDirectory, key, deviceId, Token), Token);
                row.Update(st);
            });
    }

    private async Task RestoreRequestedAsync(AddonRow row)
    {
        if (busy) return;
        bool yes;
        dialogOpen = true;
        try { yes = await ConfirmAsync("恢复上一版", $"将恢复「{row.Addon.DisplayName}」的上一版备份。\n\n恢复后会关闭自动更新以保留旧版，个人设置（WTF）不受影响。"); }
        finally { dialogOpen = false; }
        if (!yes) return;
        await RunAsync(async () =>
        {
            // Save the opt-out before restoring; a failed save must not lead to an automatic re-upgrade.
            var wasAutomatic = settings.AutoUpdate;
            settings.AutoUpdate = false;
            try { store.Save(settings); }
            catch { settings.AutoUpdate = wasAutomatic; throw; }
            changingControls = true; automatic.IsChecked = false; changingControls = false;
            pending.Clear();
            var reporter = new Progress<string>(message => SetStatus(message));
            await Task.Run(() => service.RestoreAsync(row.Addon, settings.GameDirectory, reporter, Token), Token);
            var key = settings.GetAddonKey(row.Addon.Id);
            var deviceId = settings.EnsureDeviceId();
            row.Update(await Task.Run(() => service.CheckAsync(row.Addon, settings.GameDirectory, key, deviceId, Token), Token));
            SetStatus($"{row.Addon.DisplayName} 已恢复，自动更新已关闭。");
        });
    }

    private async Task ShowNotesAsync(AddonDefinition addon, ReleaseManifest release)
    {
        dialogOpen = true;
        try
        {
            var body = $"适配：{release.Compatibility.Product} · {release.Compatibility.Client}\n\n" +
                       "本版变化\n" + string.Join("\n", release.Changes.Select(x => "• " + x)) +
                       "\n\n验证范围\n" + string.Join("\n", release.Validation.Select(x => "• " + x));
            var notesBox = new TextBox
            {
                IsReadOnly = true,
                AcceptsReturn = true,
                TextWrapping = TextWrapping.Wrap,
                Height = 260,
                Background = Well,
                BorderBrush = Line,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(12),
                FontSize = 12,
                Foreground = Ink,
                Text = body
            };
            ScrollViewer.SetVerticalScrollBarVisibility(notesBox, ScrollBarVisibility.Auto);
            var dialog = new Window
            {
                Title = $"{addon.DisplayName} v{release.Version}",
                Width = 520,
                SizeToContent = SizeToContent.Height,
                CanResize = false,
                WindowStartupLocation = WindowStartupLocation.CenterOwner,
                Background = Bg
            };
            var close = MakeButton("关闭", () => { dialog.Close(); return Task.CompletedTask; }, primary: true);
            close.HorizontalAlignment = HorizontalAlignment.Right;
            dialog.Content = new StackPanel
            {
                Margin = new Thickness(24), Spacing = 14,
                Children =
                {
                    Text($"{addon.DisplayName}  v{release.Version} · {(release.Channel == "trial" ? "试用版" : "正式版")}", 18, true),
                    notesBox,
                    close
                }
            };
            await dialog.ShowDialog(this);
        }
        finally { dialogOpen = false; }
    }

    private void ApplyEnabledState()
    {
        foreach (var control in mutationControls) control.IsEnabled = !busy && !exitRequested;
        foreach (var row in rows.Values) row.ApplyEnabledState(!busy && !exitRequested);
    }

    private bool TrySave()
    {
        try { store.Save(settings); return true; }
        catch (Exception ex) { SetStatus("设置未保存。" + FriendlyError(ex), true); return false; }
    }

    private void SetStatus(string value, bool error = false)
    {
        statusText.Text = value;
        statusText.Foreground = error ? Warning : Muted;
    }

    private static string FriendlyError(Exception ex) => ex switch
    {
        UnauthorizedAccessException => "无法写入该目录，请检查文件夹权限。",
        HttpRequestException => "暂时无法连接官网，请检查网络后重试。",
        TaskCanceledException => "请求超时，请稍后重试。",
        IOException => "文件操作未完成，请退出游戏并检查权限后重试。\n" + ex.Message,
        _ => ex.Message
    };

    private async Task OpenLinkAsync(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception ex) { await NoticeAsync("无法打开浏览器", FriendlyError(ex) + "\n请手动访问 https://afabiaoge.xyz/"); }
    }

    private async Task<bool> ConfirmAsync(string title, string message)
    {
        var dialog = new Window
        {
            Title = title, Width = 460, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, Background = Bg
        };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, HorizontalAlignment = HorizontalAlignment.Right };
        buttons.Children.Add(MakeButton("取消", () => { dialog.Close(false); return Task.CompletedTask; }));
        buttons.Children.Add(MakeButton("确认恢复", () => { dialog.Close(true); return Task.CompletedTask; }, primary: true));
        dialog.Content = new StackPanel { Margin = new Thickness(24), Spacing = 18, Children = { Text(title, 20, true), Text(message), buttons } };
        return await dialog.ShowDialog<bool>(this);
    }

    private async Task NoticeAsync(string title, string message)
    {
        var dialog = new Window
        {
            Title = title, Width = 460, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, Background = Bg
        };
        var ok = MakeButton("知道了", () => { dialog.Close(); return Task.CompletedTask; }, primary: true);
        ok.HorizontalAlignment = HorizontalAlignment.Right;
        dialog.Content = new StackPanel { Margin = new Thickness(24), Spacing = 18, Children = { Text(title, 20, true), Text(message), ok } };
        await dialog.ShowDialog(this);
    }

    private void OnClosing(object? sender, WindowClosingEventArgs args)
    {
        if (!busy)
        {
            if (managerUpdates is not null)
            {
                var scheduled = managerUpdates.ApplyAfterExit(settings.AutoUpdateManager, restartManager, addonOperationBusy: false);
                if (restartManager && !scheduled)
                {
                    args.Cancel = true;
                    restartManager = false;
                    exitRequested = false;
                    timer.Start();
                    ApplyEnabledState();
                    RefreshManagerUpdates();
                }
            }
            return;
        }
        args.Cancel = true;
        exitRequested = true;
        timer.Stop();
        operationCancellation?.Cancel();
        ApplyEnabledState();
        SetStatus("正在完成当前文件操作并安全退出…");
    }

    private sealed class AddonRow
    {
        private readonly MainWindow owner;
        private readonly CheckBox managed;
        private readonly TextBlock versionText, notice;
        private readonly Button details, restore, keyButton, install;
        private AddonStatus? status;
        public AddonDefinition Addon { get; }
        public Border Surface { get; }

        public AddonRow(AddonDefinition addon, MainWindow owner)
        {
            Addon = addon;
            this.owner = owner;

            managed = new CheckBox
            {
                Content = addon.DisplayName,
                IsChecked = owner.settings.ManagedAddons.Contains(addon.Id),
                FontSize = 15,
                FontWeight = FontWeight.SemiBold,
                VerticalAlignment = VerticalAlignment.Center
            };
            managed.IsCheckedChanged += async (_, _) =>
            {
                if (owner.busy || owner.changingControls) return;
                var previous = owner.settings.ManagedAddons.ToList();
                if (managed.IsChecked == true && !owner.settings.ManagedAddons.Contains(addon.Id)) owner.settings.ManagedAddons.Add(addon.Id);
                if (managed.IsChecked != true) { owner.settings.ManagedAddons.Remove(addon.Id); owner.pending.Remove(addon.Id); }
                if (!owner.TrySave())
                {
                    owner.settings.ManagedAddons = previous; owner.changingControls = true;
                    managed.IsChecked = previous.Contains(addon.Id); owner.changingControls = false;
                }
                RefreshIdleNotice();
                ApplyEnabledState(true);
                if (managed.IsChecked == true && owner.settings.AutoUpdate) await owner.RunAsync(() => owner.CheckAndUpdateAsync(true));
            };

            versionText = new TextBlock
            {
                Text = "等待检查",
                FontSize = 12,
                Foreground = Muted,
                VerticalAlignment = VerticalAlignment.Center
            };

            notice = new TextBlock
            {
                Text = managed.IsChecked == true ? addon.Description : "未勾选，不自动维护",
                FontSize = 12,
                Foreground = Muted,
                TextTrimming = TextTrimming.CharacterEllipsis
            };

            var titleLine = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Spacing = 10,
                Children = { managed, versionText }
            };
            var left = new StackPanel
            {
                Spacing = 4,
                VerticalAlignment = VerticalAlignment.Center,
                Children = { titleLine, notice }
            };

            details = MakeButton("说明", () => status?.Latest is { } rel ? owner.ShowNotesAsync(Addon, rel) : Task.CompletedTask, compact: true);
            details.IsVisible = false;
            restore = MakeButton("恢复", () => owner.RestoreRequestedAsync(this), compact: true);
            restore.IsVisible = false;
            keyButton = MakeButton("输入 Key", () => owner.UnlockKeyRequestedAsync(this), compact: true);
            keyButton.IsVisible = addon.RequiresKey;
            install = MakeButton("下载", () => owner.InstallRequestedAsync(this), compact: true);

            var right = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Spacing = 8,
                VerticalAlignment = VerticalAlignment.Center,
                Children = { details, restore, keyButton, install }
            };

            var layout = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 12 };
            layout.Children.Add(left);
            Grid.SetColumn(right, 1);
            layout.Children.Add(right);
            Surface = MainWindow.Surface(layout, new Thickness(16, 12));
        }

        public void SyncManagedCheck(bool isChecked)
        {
            owner.changingControls = true;
            managed.IsChecked = isChecked;
            owner.changingControls = false;
        }

        public void Update(AddonStatus value)
        {
            status = value;
            details.IsVisible = value.Latest is not null;
            var hasKey = Addon.RequiresKey && !string.IsNullOrWhiteSpace(owner.settings.GetAddonKey(Addon.Id));
            keyButton.IsVisible = Addon.RequiresKey;
            keyButton.Content = hasKey ? "Key" : "输入 Key";

            if (value.Error is not null)
            {
                versionText.Text = value.InstalledVersion is null ? "未安装" : $"v{value.InstalledVersion}";
                versionText.Foreground = Warning;
                versionText.FontWeight = FontWeight.Normal;
                SetNotice(value.Error, error: true);
            }
            else if (value.NeedsKey)
            {
                var latestVer = value.Latest is not null ? $"最新 v{value.Latest.Version}" : "需解锁";
                versionText.Text = value.InstalledVersion is null ? $"需 Key 解锁 · {latestVer}" : $"v{value.InstalledVersion} · 需 Key 解锁";
                versionText.Foreground = Warning;
                versionText.FontWeight = FontWeight.SemiBold;
                SetNotice("惩戒骑 / 防骑专版，输入激活 Key 后即可下载与自动更新");
            }
            else if (value.Latest is not null)
            {
                if (value.InstalledVersion is null)
                {
                    versionText.Text = $"未安装 · 最新 v{value.Latest.Version}";
                    versionText.Foreground = Accent;
                    versionText.FontWeight = FontWeight.SemiBold;
                }
                else if (value.CanInstall)
                {
                    versionText.Text = $"v{value.InstalledVersion} → v{value.Latest.Version}";
                    versionText.Foreground = Accent;
                    versionText.FontWeight = FontWeight.SemiBold;
                }
                else
                {
                    versionText.Text = $"v{value.InstalledVersion} · 最新";
                    versionText.Foreground = Success;
                    versionText.FontWeight = FontWeight.Normal;
                }
                RefreshIdleNotice();
            }
            else
            {
                versionText.Text = value.InstalledVersion is null ? "未安装" : $"v{value.InstalledVersion}";
                versionText.Foreground = Muted;
                versionText.FontWeight = FontWeight.Normal;
                SetNotice("暂时无法获取最新版本", error: true);
            }

            install.Content = value.NeedsKey ? "解锁下载" : value.InstalledVersion is null ? "下载" : value.CanInstall ? "更新" : "最新";
            ApplyEnabledState(!owner.busy);
        }

        public void SetNotice(string message, bool error = false)
        {
            notice.Text = message;
            notice.Foreground = error ? Warning : Muted;
        }

        private void RefreshIdleNotice()
        {
            if (status?.Error is not null || status?.NeedsKey == true) return;
            if (managed.IsChecked != true) SetNotice("未勾选，不自动维护");
            else if (status?.CanInstall == true) SetNotice(status.InstalledVersion is null ? Addon.Description : "发现新版本，可点击更新");
            else SetNotice(Addon.Description);
        }

        public void ApplyEnabledState(bool enabled)
        {
            var isManaged = managed.IsChecked == true;
            var needsKeyUnlock = Addon.RequiresKey && (status?.NeedsKey == true || string.IsNullOrWhiteSpace(owner.settings.GetAddonKey(Addon.Id)));
            var canInstall = enabled && (needsKeyUnlock || (isManaged && status?.CanInstall == true));
            managed.IsEnabled = enabled;
            details.IsEnabled = enabled && status?.Latest is not null;
            keyButton.IsEnabled = enabled;
            install.IsEnabled = canInstall;
            install.Background = canInstall ? Accent : Raised;
            install.Foreground = canInstall ? OnAccent : Ink;
            install.BorderBrush = canInstall ? Accent : Line;
            var hasBackup = false;
            try { hasBackup = owner.service.HasBackup(Addon, owner.settings.GameDirectory); }
            catch { hasBackup = false; }
            restore.IsVisible = hasBackup;
            restore.IsEnabled = enabled && isManaged && hasBackup;
        }
    }
}
