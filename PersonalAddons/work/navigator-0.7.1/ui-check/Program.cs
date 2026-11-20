using Avalonia;
using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Input.Platform;
using Avalonia.Interactivity;
using Avalonia.Media;
using Avalonia.Themes.Fluent;
using Avalonia.Styling;
using Avalonia.Threading;
using Avalonia.VisualTree;
using MyForeverManager.Desktop;
using MyForeverManager.Core;
using System.Reflection;

class Probe : Application
{
    public override void Initialize(){RequestedThemeVariant=ThemeVariant.Dark;Styles.Add(new FluentTheme());}
    [STAThread]
    public static int Main(string[] args)
    {
        if(args.Length==2 && args[0]=="--saved-check")
        {
            var question=new NavigatorBridge().LatestSavedQuestion(args[1],CancellationToken.None);
            if (question is null) throw new Exception("No saved pending question");
            Console.WriteLine("Recovered a pending game question, length="+question.Question.Length+"; contents remain private; no provider called.");
            return 0;
        }
        if(args.Length==3 && args[0]=="--model")
        {
            // Only our synthetic fixture is used. Keep the local provider credentials in memory.
            var scratch=Directory.CreateTempSubdirectory("mfn-live-question-");
            try{
                var cfg=new BehaviorAiSettingsStore(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),"Library/Application Support/MyForeverManager")).Load();
                var q=NavigatorClipboard.ReadQuestion(File.ReadAllText(args[1]));
                if(q.Question!="林中的群狼这个任务怎么做" || q.QuestId!=33)throw new Exception("synthetic fixture only");
                var result=new NavigatorAiService(scratch.FullName).AnswerAsync(cfg,q).GetAwaiter().GetResult();
                File.WriteAllText(args[2],NavigatorClipboard.WriteReply(q,result.Answer));
                Console.WriteLine($"model={cfg.Model}, cache={result.FromCache}, returned steps={result.Answer.Steps.Count}");
                return 0;
            }finally{scratch.Delete(true);}
        }
        AppBuilder.Configure<Probe>().UseSkia().UseHeadless(new AvaloniaHeadlessPlatformOptions{UseHeadlessDrawing=false}).SetupWithoutStarting();
        using var stop=new CancellationTokenSource();
        int rc=1;
        Dispatcher.UIThread.Post(async ()=>{
            try{
                string original=File.ReadAllText(args[0]);
                var state=Directory.CreateTempSubdirectory("mfn-ui-check-");
                try{
                    var store=new SettingsStore(state.FullName);
                    new BehaviorAiSettingsStore(state.FullName).Save(new(){Provider="custom",Model="问路测试",Endpoint="http://127.0.0.1:42813/v1"});
                    var window=new MainWindow(store,"isolated fixture",false);
                    var build=typeof(MainWindow).GetMethod("BuildNavigatorPage",BindingFlags.NonPublic|BindingFlags.Instance)!;
                    window.Content=build.Invoke(window,null);
                    window.Width=880; window.Height=850; window.Show();
                    await Task.Delay(200);
                    Button Action(string name)=>window.GetVisualDescendants().OfType<Button>().Single(b=>b.Content as string==name);
                    await window.Clipboard!.SetTextAsync(original);
                    Action("粘贴问题并询问").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    var until=DateTime.UtcNow.AddSeconds(15);
                    while(!Action("复制答复").IsVisible && DateTime.UtcNow<until) await Task.Delay(80);
                    if(!Action("复制答复").IsVisible)throw new Exception("reply missing");
                    if(!window.GetVisualDescendants().OfType<TextBlock>().Any(t=>t.Text=="林中的群狼这个任务怎么做" && t.IsEffectivelyVisible))throw new Exception("original question not visible");
                    Action("复制答复").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    await Task.Delay(150);
                    File.WriteAllText(args[1],await window.Clipboard.TryGetTextAsync() ?? "");
                    AvaloniaHeadlessPlatform.ForceRenderTimerTick(2);
                    using var frame=window.CaptureRenderedFrame() ?? throw new Exception("no pixels");
                    frame.Save(args[2]); Console.WriteLine("PASS real desktop page, isolated clipboard, loopback provider, visible question and answer");rc=0;
                    window.Hide();
                } finally {state.Delete(true);}
            }catch(Exception e){Console.Error.WriteLine(e.Message);}
            finally{stop.Cancel();}
        });
        Dispatcher.UIThread.MainLoop(stop.Token);return rc;
    }
}
