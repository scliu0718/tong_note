using System;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Platform;
using Microsoft.Web.WebView2.Core;

namespace Tonote.App;

/// <summary>
/// Avalonia 里承载 WebView2：NativeControlHost 建一个 Win32 子窗口，
/// 再用 CoreWebView2Controller 把浏览器挂上去。不依赖 WPF / WinForms 控件。
/// </summary>
public sealed class WebView2Host : NativeControlHost
{
    private readonly string _userDataFolder;
    private IntPtr _hwnd;
    private CoreWebView2Controller? _controller;
    private CoreWebView2? _webView;
    private string? _pendingUrl;
    private string? _lastUrl;
    private bool _ready;
    private bool _initializing;
    private bool _recovering;
    // 每次重建 WebView2 控制器都换一代；旧控制器迟到的崩溃事件必须忽略，
    // 否则会连续触发多次重建，形成每 2 秒一次的崩溃恢复死循环。
    private int _generation;
    private Avalonia.Threading.DispatcherTimer? _rebuildTimer;

    public WebView2Host(string userDataFolder)
    {
        _userDataFolder = userDataFolder;
        PropertyChanged += (_, args) =>
        {
            if (args.Property == BoundsProperty) Resize();
        };
        LayoutUpdated += (_, _) => Resize();
    }

    public bool IsReady => _ready;

    public CoreWebView2? WebView => _webView;

    public event Action<string>? WebMessageReceived;

    public event Action? Ready;

    public event Action<string>? Failed;

    /// <summary>WebView2 渲染 / 浏览器进程崩溃或无响应（宿主已开始自动恢复，页面重新就绪后会再收到 ready 消息）。</summary>
    public event Action<string>? Crashed;

    /// <summary>等待浏览器初始化完成后再导航；未完成就先记下来。</summary>
    public void Navigate(string url)
    {
        _lastUrl = url;
        if (_ready && _webView != null)
            _webView.Navigate(url);
        else
            _pendingUrl = url;
    }

    public Task<string?> ExecuteScriptAsync(string script)
        => _webView == null ? Task.FromResult<string?>(null) : _webView.ExecuteScriptAsync(script);

    protected override IPlatformHandle CreateNativeControlCore(IPlatformHandle parent)
    {
        if (!OperatingSystem.IsWindows())
            return base.CreateNativeControlCore(parent);

        _hwnd = Win32.CreateChildWindow(parent.Handle);
        DiagnosticLog.Trace("editor", $"Host.CreateNative hwnd={_hwnd} gen={_generation}");
        if (_hwnd == IntPtr.Zero)
        {
            Failed?.Invoke("无法创建 WebView2 宿主窗口");
            return base.CreateNativeControlCore(parent);
        }

        _ = InitializeAsync();
        return new PlatformHandle(_hwnd, "HWND");
    }

    protected override void DestroyNativeControlCore(IPlatformHandle control)
    {
        _generation++;
        _rebuildTimer?.Stop();
        _controller?.Close();
        _controller = null;
        _webView = null;
        _ready = false;
        if (_hwnd != IntPtr.Zero)
        {
            Win32.DestroyChildWindow(_hwnd);
            _hwnd = IntPtr.Zero;
        }
        base.DestroyNativeControlCore(control);
    }

    private async Task InitializeAsync()
    {
        DiagnosticLog.Trace("editor", $"Host.Init.enter init={_initializing} hwnd={_hwnd} gen={_generation}");
        if (_initializing || _hwnd == IntPtr.Zero) return;
        _initializing = true;
        try
        {
            Directory.CreateDirectory(_userDataFolder);
            // 诊断：本机 WebView2 子进程启动即 Crashed(exit=5)/Browser Unexpected(0x80000003)，
            // 同版本 Runtime 在其他应用正常。尝试关闭沙箱排除沙箱初始化失败。
            var options = new CoreWebView2EnvironmentOptions
            {
                AdditionalBrowserArguments = "--no-sandbox"
            };
            var environment = await CoreWebView2Environment.CreateAsync(
                browserExecutableFolder: null,
                userDataFolder: _userDataFolder,
                options: options);
            DiagnosticLog.Trace("editor", "Host.Init.environment ok args=" + options.AdditionalBrowserArguments);
            _controller = await environment.CreateCoreWebView2ControllerAsync(_hwnd);
            _webView = _controller.CoreWebView2;
            var generation = ++_generation;
            _recovering = false;
            // 重建/加载期间默认背景设为白色，避免原生 HWND 露出黑板一闪而过（编辑器正文本就是白底）。
            _controller.DefaultBackgroundColor = Color.FromArgb(0xFF, 0xFF, 0xFF, 0xFF);
            _webView.Settings.IsWebMessageEnabled = true;
            _webView.Settings.IsStatusBarEnabled = false;
            _webView.Settings.AreDefaultContextMenusEnabled = true;
            // W-18：编辑器内的外链绝不在 WebView 里导航，改成系统浏览器打开。
            // 编辑器自身用 file:///…/editor.html 加载，这部分放行。
            _webView.NavigationStarting += (_, args) =>
            {
                var uri = args.Uri ?? "";
                if (uri.StartsWith("file:", StringComparison.OrdinalIgnoreCase)
                    || uri.StartsWith("data:", StringComparison.OrdinalIgnoreCase)
                    || uri.StartsWith("about:", StringComparison.OrdinalIgnoreCase))
                    return;
                args.Cancel = true;
                if (!RichTextEditor.IsSafeUrl(uri))
                {
                    DiagnosticLog.Write("editor", "已拦截编辑器内不安全导航：" + uri);
                    return;
                }
                try { BrowserLauncher.Open(uri); }
                catch (Exception error) { DiagnosticLog.Write("editor", "打开外链失败：" + error.Message); }
            };
            _webView.WebMessageReceived += (_, args) =>
                Avalonia.Threading.Dispatcher.UIThread.Post(
                    () => WebMessageReceived?.Invoke(args.WebMessageAsJson));
            // 渲染进程崩溃 / 卡死时页面会变成一片白、点击没有光标；必须自动恢复，不能等用户重启程序。
            _webView.ProcessFailed += (_, args) =>
            {
                var kind = args.ProcessFailedKind;
                int exitCode = -1;
                string reason = "?";
                try { exitCode = args.ExitCode; } catch { }
                try { reason = args.Reason.ToString(); } catch { }
                Avalonia.Threading.Dispatcher.UIThread.Post(() => OnProcessFailed(kind, generation, exitCode, reason));
            };
            Resize();
            _controller.IsVisible = true;
            _ready = true;
            DiagnosticLog.Trace("editor", $"Host.Init.ready gen={generation} pendingUrl={_pendingUrl != null}");
            Ready?.Invoke();
            // 重建场景：controller 是新的空白页，editor.html 不会自动加载。
            // 用 _pendingUrl（显式 Navigate 请求）优先，否则回退到 _lastUrl（上次加载的编辑器页），
            // 否则页面 JS（window.tn）永远不存在 → 页面不回 ready → 编辑区白屏。
            var targetUrl = _pendingUrl ?? _lastUrl;
            if (targetUrl != null)
            {
                _webView.Navigate(targetUrl);
                _pendingUrl = null;
            }
        }
        catch (Exception error)
        {
            DiagnosticLog.Trace("editor", "Host.Init.failed gen=" + _generation + " err=" + error.GetType().Name + ": " + error.Message);
            Failed?.Invoke(error.Message);
        }
        finally
        {
            _initializing = false;
        }
    }

    private void OnProcessFailed(CoreWebView2ProcessFailedKind kind, int generation, int exitCode = -1, string reason = "?")
    {
        DiagnosticLog.Trace("editor", $"Host.ProcessFailed kind={kind} exit={exitCode} reason={reason} evtGen={generation} curGen={_generation} recovering={_recovering} ready={_ready}");
        // 旧控制器在销毁过程中还会发一串 Gpu/Utility/RenderProcessExited；全部忽略。
        if (generation != _generation) return;
        if (_recovering)
        {
            DiagnosticLog.Write("editor", "WebView2 恢复中，忽略重复崩溃事件：" + kind);
            return;
        }
        DiagnosticLog.Write("editor", "WebView2 进程异常：" + kind);
        try
        {
            switch (kind)
            {
                case CoreWebView2ProcessFailedKind.BrowserProcessExited:
                    // 整个浏览器进程没了：作废当前代，只重建一次控制器并重新加载编辑器页面。
                    _recovering = true;
                    _generation++;
                    Crashed?.Invoke(kind.ToString());
                    _ready = false;
                    try { _controller?.Close(); } catch { /* 已失效 */ }
                    _controller = null;
                    _webView = null;
                    _pendingUrl = _lastUrl;
                    _rebuildTimer?.Stop();
                    _rebuildTimer = new Avalonia.Threading.DispatcherTimer
                    {
                        Interval = TimeSpan.FromMilliseconds(700)
                    };
                    _rebuildTimer.Tick += (_, _) =>
                    {
                        _rebuildTimer.Stop();
                        DiagnosticLog.Trace("editor", $"Host.RebuildTick hwnd={_hwnd} gen={_generation}");
                        if (_hwnd != IntPtr.Zero) _ = InitializeAsync();
                    };
                    _rebuildTimer.Start();
                    DiagnosticLog.Trace("editor", $"Host.BrowserExited scheduled rebuild gen={_generation}");
                    break;
                case CoreWebView2ProcessFailedKind.RenderProcessExited:
                case CoreWebView2ProcessFailedKind.RenderProcessUnresponsive:
                case CoreWebView2ProcessFailedKind.FrameRenderProcessExited:
                    // 渲染进程崩溃 / 卡死：重新载入页面，页面就绪后会发 ready，由编辑器重新写入当前笔记。
                    // GPU / Utility 退出不需要恢复，绝不能提前置位阻塞真正的渲染崩溃。
                    _recovering = true;
                    Crashed?.Invoke(kind.ToString());
                    // 渲染进程事件可能比 BrowserProcessExited 晚到，此时控制器已关闭；
                    // 不能对已 disposed 的 CoreWebView2 调 Reload，否则恢复彻底中断。
                    if (_controller == null || _webView == null || !_ready) break;
                    try { _webView.Reload(); }
                    catch (Exception error)
                    {
                        DiagnosticLog.Write("editor", "渲染进程重载失败：" + error.Message);
                        _recovering = false;
                    }
                    break;
            }
        }
        catch (Exception error)
        {
            DiagnosticLog.Write("editor", "WebView2 恢复失败：" + error.Message);
            _recovering = false;
        }
    }

    private void Resize()
    {
        if (_controller == null || _hwnd == IntPtr.Zero)
            return;
        if (!Win32.ClientRect(_hwnd, out var rect))
            return;
        var width = rect.Right - rect.Left;
        var height = rect.Bottom - rect.Top;
        if (width <= 0 || height <= 0)
            return;
        try
        {
            _controller.Bounds = new Rectangle(0, 0, width, height);
        }
        catch
        {
            // 窗口正在销毁时会抛，忽略
        }
    }

    private static class Win32
    {
        private const int WsChild = 0x40000000;
        private const int WsVisible = 0x10000000;
        private const int WsClipChildren = 0x02000000;
        private const int WsClipSiblings = 0x04000000;

        [StructLayout(LayoutKind.Sequential)]
        public struct Rect
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateWindowExW(
            int exStyle, string className, string windowName, int style,
            int x, int y, int width, int height,
            IntPtr parent, IntPtr menu, IntPtr instance, IntPtr param);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DestroyWindow(IntPtr window);

        [DllImport("user32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetClientRect(IntPtr window, out Rect rect);

        // 用白色背景画刷把子窗口涂白，避免 WebView2 controller 就绪前露出原生 HWND 的黑底一闪。
        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateSolidBrush(int colorRef);

        [DllImport("gdi32.dll")]
        private static extern IntPtr GetStockObject(int index);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SetClassLongPtr(IntPtr hWnd, int nIndex, IntPtr dwNewLong);

        private const int GclpHbrBackground = -10;
        private const int WindowsConstant = 5;      // WHITE_BRUSH

        public static IntPtr CreateChildWindow(IntPtr parent)
        {
            var hwnd = CreateWindowExW(0, "static", "",
                WsChild | WsVisible | WsClipChildren | WsClipSiblings,
                0, 0, 1, 1, parent, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
            // static 窗口类默认背景可能偏深：换成白色画刷，加载期间不再黑一下。
            var white = GetStockObject(WindowsConstant);
            if (hwnd != IntPtr.Zero && white != IntPtr.Zero)
                SetClassLongPtr(hwnd, GclpHbrBackground, white);
            return hwnd;
        }

        public static void DestroyChildWindow(IntPtr window) => DestroyWindow(window);

        public static bool ClientRect(IntPtr window, out Rect rect) => GetClientRect(window, out rect);
    }
}
