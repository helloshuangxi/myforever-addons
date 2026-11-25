using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using MyForeverManager.Core;

namespace MyForeverManager.Desktop;

public sealed partial class MainWindow
{
    private ManagerAppUpdateBackend? managerBackend;
    private ManagerAppUpdates? managerUpdates;
    private CancellationTokenSource? managerCancellation;
    private DateTimeOffset lastManagerAttempt = DateTimeOffset.MinValue;
    private TextBlock managerNotice = new();
    private Button managerCheck = new(), managerRestart = new();
    private bool managerClosed, restartManager;

    private void InitializeManagerUpdates()
    {
        managerBackend = new ManagerAppUpdateBackend();
        managerUpdates = new ManagerAppUpdates(managerBackend);
        managerUpdates.Changed += () => Dispatcher.UIThread.Post(() =>
        { if (!managerClosed) RefreshManagerUpdates(); });
    }

    private Control ManagerUpdatesPanel()
    {
        var automaticManager = new CheckBox
        {
            Content = "自动更新客户端",
            IsChecked = settings.AutoUpdateManager,
            FontSize = 12,
            MinHeight = 26,
            VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(automaticManager, "自动更新管理器自身");
        automaticManager.IsCheckedChanged += async (_, _) =>
        {
            var previous = settings.AutoUpdateManager;
            if (previous == (automaticManager.IsChecked == true)) return;
            settings.AutoUpdateManager = automaticManager.IsChecked == true;
            try { store.Save(settings); }
            catch
            {
                settings.AutoUpdateManager = previous;
                automaticManager.IsChecked = previous;
                managerNotice.Text = "客户端更新选项未保存。";
                return;
            }
            if (!settings.AutoUpdateManager) managerCancellation?.Cancel();
            else await CheckManagerAsync(automatic: true);
            RefreshManagerUpdates();
        };

        managerNotice = new TextBlock
        {
            Text = "",
            FontSize = 12,
            Foreground = Muted,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center
        };
        managerCheck = MakeButton("检查客户端", () => CheckManagerAsync(automatic: false), compact: true);
        managerRestart = MakeButton("重启更新", () =>
        {
            restartManager = true;
            Close(); // OnClosing first finishes/cancels any game-addon transaction.
            return Task.CompletedTask;
        }, primary: true, compact: true);

        var left = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*"), ColumnSpacing = 12 };
        left.Children.Add(automaticManager);
        Grid.SetColumn(managerNotice, 1);
        left.Children.Add(managerNotice);

        var right = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 8,
            VerticalAlignment = VerticalAlignment.Center,
            Children = { managerCheck, managerRestart }
        };

        var row = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), ColumnSpacing = 12 };
        row.Children.Add(left);
        Grid.SetColumn(right, 1);
        row.Children.Add(right);
        RefreshManagerUpdates();
        return row;
    }

    private void RefreshManagerUpdates()
    {
        if (managerUpdates is null) return;
        managerNotice.Text = managerUpdates.ReadyRelease is { } ready && managerUpdates.Phase == ManagerAppUpdatePhase.Idle
            ? $"客户端 v{ready.Version} 已就绪，可重启更新。"
            : managerUpdates.Message;
        managerNotice.Foreground = managerUpdates.Phase == ManagerAppUpdatePhase.Failed ? Warning : Muted;
        managerCheck.IsEnabled = !managerUpdates.IsWorking && !exitRequested;
        managerRestart.IsVisible = managerUpdates.IsReady;
        managerRestart.IsEnabled = !exitRequested;
    }

    private async Task CheckManagerAsync(bool automatic)
    {
        if (managerUpdates is null || managerUpdates.IsWorking || managerClosed || exitRequested) return;
        if (automatic && !settings.AutoUpdateManager) return;
        lastManagerAttempt = DateTimeOffset.UtcNow;
        using var cancellation = new CancellationTokenSource();
        managerCancellation = cancellation;
        try { await managerUpdates.CheckAndDownloadAsync(automatic, settings.AutoUpdateManager, cancellation.Token); }
        finally
        {
            managerCancellation = null;
            if (!managerClosed) RefreshManagerUpdates();
        }
    }

    private void CloseManagerUpdates()
    {
        managerClosed = true;
        managerCancellation?.Cancel();
        managerBackend?.Dispose();
    }
}
