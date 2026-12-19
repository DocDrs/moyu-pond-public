using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows.Forms;

internal static class Program
{
    internal const string BridgeVersion = "v1.7-shell-raise-bitmap";
    [STAThread] static void Main(string[] args)
    {
        // Startup registration is independent of WinForms, the desktop and Explorer.
        if (args.Length > 0 && args[0] == "--startup") {
            Environment.ExitCode = StartupRegistration.Run(args);
            return;
        }
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        if (args.Length == 2 && args[0] == "--icon-self-test") {
            AppIcon.SelfTest(args[1]);
            return;
        }
        if (args.Length == 2 && args[0] == "--bitmap-fixture") {
            BitmapFixture.Run(args[1]);
            return;
        }
        if (args.Length == 2 && args[0] == "--selftest-layered") {
            var rows = new List<object>();
            using var parent = new LayeredFixture(IntPtr.Zero, 0);
            foreach (int style in new[] { 0, 0x20 }) {
                using var child = new LayeredFixture(parent.Handle, style);
                Marshal.SetLastPInvokeError(0);
                var old = Native.SetWindowLongPtr(child.Handle, -20, new IntPtr(0x00080000L));
                int styleError = Marshal.GetLastWin32Error();
                Marshal.SetLastPInvokeError(0);
                bool alphaOk = Native.SetLayeredWindowAttributes(child.Handle, 0, 255, 2);
                int alphaError = Marshal.GetLastWin32Error();
                rows.Add(new { requested_class_style = style, class_style_hex = Native.GetClassLongPtr(child.Handle, -26).ToInt64().ToString("X"),
                    layered_bit_set = (Native.GetWindowLongPtr(child.Handle, -20).ToInt64() & 0x80000L) != 0,
                    style_bit_applied = (Native.GetWindowLongPtr(child.Handle, -20).ToInt64() & 0x80000L) != 0,
                    style_return = old.ToInt64(), style_error = styleError,
                    alpha_call_ok = alphaOk, alpha_error = alphaError });
                if (style == 0 && !alphaOk) Environment.ExitCode = 1;
            }
            File.WriteAllText(args[1], JsonSerializer.Serialize(new { bridge_version = BridgeVersion, cases = rows }, Native.JsonOptions));
            return;
        }
        if (args.Length == 1 && args[0] == "--probe")
        {
            var rows = new List<object>();
            Native.EnumWindows((h, _) => {
                var cls = Native.Class(h);
                if (cls is "Progman" or "WorkerW") {
                    Native.GetWindowRect(h, out var r);
                    rows.Add(new { hwnd = h.ToInt64().ToString(), cls, rect = r, defview = Native.FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null).ToInt64().ToString() });
                }
                return true;
            }, IntPtr.Zero);
            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "probe.json"), JsonSerializer.Serialize(new { windows = rows, monitors = Screen.AllScreens.Select(s => new { s.DeviceName, s.Bounds, s.Primary }) }, Native.JsonOptions));
            return;
        }
        if (args.Length < 3) return;
        var hwnd = new IntPtr(long.Parse(args[0]));
        int pid = int.Parse(args[1]);
        Native.GetWindowThreadProcessId(hwnd, out uint owner);
        if (!Native.IsWindow(hwnd) || owner != pid) return;
        Directory.CreateDirectory(args[2]);
        if (args.Length > 3 && args[3] == "--inspect") {
            Native.GetWindowRect(hwnd, out var rect);
            File.WriteAllText(Path.Combine(args[2], "inspection.json"), JsonSerializer.Serialize(new { bridge_version = BridgeVersion, class_style_hex = Native.GetClassLongPtr(hwnd, -26).ToInt64().ToString("X"), parent = Native.GetParent(hwnd).ToInt64().ToString(), style = Native.GetWindowLongPtr(hwnd, -16).ToInt64().ToString(), ex_style = Native.GetWindowLongPtr(hwnd, -20).ToInt64().ToString(), visible = Native.IsWindowVisible(hwnd), rect }, Native.JsonOptions));
            return;
        }
        if (args.Length > 3 && args[3] == "--layered-check") {
            var originalParent = Native.GetParent(hwnd);
            var originalStyle = Native.GetWindowLongPtr(hwnd, -16);
            var originalExStyle = Native.GetWindowLongPtr(hwnd, -20);
            bool originalVisible = Native.IsWindowVisible(hwnd);
            Native.GetWindowRect(hwnd, out var originalRect);
            var placement = new Native.WINDOWPLACEMENT { length = Marshal.SizeOf<Native.WINDOWPLACEMENT>() };
            Native.GetWindowPlacement(hwnd, ref placement);
            using var parent = new LayeredFixture(IntPtr.Zero, 0);
            try {
                Native.SetWindowLongPtr(hwnd, -16, new IntPtr((originalStyle.ToInt64() & ~0x80000000L) | 0x40000000L));
                Marshal.SetLastPInvokeError(0);
                Native.SetWindowLongPtr(hwnd, -20, new IntPtr(originalExStyle.ToInt64() | 0x80000L));
                int styleError = Marshal.GetLastWin32Error();
                bool layered = (Native.GetWindowLongPtr(hwnd, -20).ToInt64() & 0x80000L) != 0;
                Marshal.SetLastPInvokeError(0);
                bool alphaOk = Native.SetLayeredWindowAttributes(hwnd, 0, 255, 2);
                int alphaError = Marshal.GetLastWin32Error();
                // WS_CHILD changes GetParent semantics even before SetParent:
                // an unparented child can report the desktop instead of NULL.
                // Verify we have not yet entered the TARGET fixture parent.
                long parentAtAlpha = Native.GetParent(hwnd).ToInt64();
                bool layeredBeforeParent = Native.GetParent(hwnd) != parent.Handle && layered && alphaOk;
                Native.SetParent(hwnd, parent.Handle);
                if (Native.GetParent(hwnd) != parent.Handle) throw new InvalidOperationException("fixture SetParent failed");
                File.WriteAllText(Path.Combine(args[2], "layered-check.json"), JsonSerializer.Serialize(new {
                    bridge_version = BridgeVersion, game_class = Native.Class(hwnd),
                    class_style_hex = Native.GetClassLongPtr(hwnd, -26).ToInt64().ToString("X"),
                    layered_bit_set = layered, style_error = styleError,
                    alpha_call_ok = alphaOk, alpha_error = alphaError,
                    parent_at_alpha = parentAtAlpha.ToString(), target_parent = parent.Handle.ToInt64().ToString(),
                    layered_before_setparent = layeredBeforeParent }, Native.JsonOptions));
            } finally {
                // Restore BEFORE destroying the fixture parent; never leave the
                // foreign game window owned by this short-lived test process.
                Native.SetParent(hwnd, originalParent);
                Native.SetWindowLongPtr(hwnd, -16, originalStyle);
                Native.SetWindowLongPtr(hwnd, -20, originalExStyle);
                Native.SetWindowPos(hwnd, IntPtr.Zero, originalRect.left, originalRect.top,
                    originalRect.right - originalRect.left, originalRect.bottom - originalRect.top, 0x0034);
                Native.SetWindowPlacement(hwnd, ref placement);
                if (!originalVisible) Native.ShowWindow(hwnd, 0);
            }
            return;
        }
        using var host = new Host(hwnd, pid, args[2]);
        if (args.Length > 3 && args[3] == "--restore-once") return;
        Application.Run(host);
    }
}

// Unshown windows reproduce the class-style constraint without changing
// Explorer, reparenting a live game, or touching a player save.
internal sealed class LayeredFixture : NativeWindow, IDisposable
{
    public LayeredFixture(IntPtr parent, int classStyle) => CreateHandle(new CreateParams {
        Caption = "MoyuLayeredFixture", Parent = parent, ClassStyle = classStyle,
        Style = parent == IntPtr.Zero ? 0 : 0x40000000, Width = 32, Height = 32 });
    public void Dispose() => DestroyHandle();
}

internal sealed class Host : ApplicationContext
{
    readonly IntPtr game;
    readonly int gamePid;
    readonly string channel;
    readonly System.Windows.Forms.Timer timer = new() { Interval = 50 };
    readonly NotifyIcon tray;
    readonly Icon trayIcon;
    readonly HotkeyWindow hotkeys;
    readonly Mutex mutex = new(false, @"Local\MoyuPondWallpaper");
    bool ownsMutex, attached, covered, leftDown, rightDown, restoring, testIgnoreCover;
    int revision, tick, eventSequence;
    IntPtr desktop, listview, iconProcess, iconBuffer, raisedDefview;
    Snapshot? saved;
    object diagnostics = new { };
    readonly List<object> adaptationCalls = new();
    readonly List<object> desktopSetup = new();
    string adaptationPath = "not_started";
    Form? testCover;
    BitmapPresenter? bitmapPresenter;
    long bitmapAttachTime;
    Rectangle monitor;
    string device = "", phase = "ready", error = "";

    public Host(IntPtr window, int pid, string folder)
    {
        game = window; gamePid = pid; channel = folder;
        hotkeys = new HotkeyWindow(() => Restore("restored"));
        trayIcon = AppIcon.Create();
        tray = new NotifyIcon { Icon = trayIcon, Text = "摸鱼塘 · 桌面池塘", Visible = false };
        var menu = new ContextMenuStrip();
        menu.Items.Add("返回池塘管理", null, (_, _) => Restore("restored"));
        menu.Items.Add("退出摸鱼塘", null, (_, _) => { Restore("restored"); Native.PostMessage(game, 0x0010, IntPtr.Zero, IntPtr.Zero); });
        tray.ContextMenuStrip = menu;
        tray.DoubleClick += (_, _) => Restore("restored");
        timer.Tick += (_, _) => Poll();
        // A surviving game can recover the exact native snapshot after bridge failure.
        var recovery = Path.Combine(channel, "snapshot.json");
        if (File.Exists(recovery)) {
            try { saved = JsonSerializer.Deserialize<Snapshot>(File.ReadAllText(recovery), Native.JsonOptions); Restore("recovered"); }
            catch (Exception ex) { error = ex.Message; }
        }
        Publish(); timer.Start();
    }
    void Poll()
    {
        if (restoring) return;
        try {
            if (!Native.IsWindow(game) || Process.GetProcessById(gamePid).HasExited) { ExitThread(); return; }
            foreach (var file in Directory.GetFiles(channel, "command-*.json").OrderBy(x => x, StringComparer.Ordinal)) {
                using var json = JsonDocument.Parse(File.ReadAllText(file));
                var c = json.RootElement;
                var op = c.GetProperty("op").GetString();
                if (op == "attach") Attach(c);
                else if (op == "restore") Restore("restored");
                else if (op == "test_restore_hotkey") Native.PostMessage(hotkeys.Handle, 0x0312, new IntPtr(1), IntPtr.Zero);
                else if (op == "diagnose") DiagnoseInput();
                else if (op == "dump") DumpDesktopTree("requested");
                else if (op == "test_cover") {
                    testCover = new Form { StartPosition = FormStartPosition.Manual, AutoScaleMode = AutoScaleMode.None, Bounds = monitor, FormBorderStyle = FormBorderStyle.None, BackColor = Color.FromArgb(24, 36, 40), TopMost = true, ShowInTaskbar = false };
                    testCover.Show(); testCover.Activate();
                    Native.GetWindowRect(testCover.Handle, out var coverRect);
                    File.WriteAllText(Path.Combine(channel, "test-cover.json"), JsonSerializer.Serialize(new { rect = coverRect, foreground = Native.GetForegroundWindow().ToInt64().ToString(), cover = testCover.Handle.ToInt64().ToString() }, Native.JsonOptions));
                    var close = new System.Windows.Forms.Timer { Interval = 1600 };
                    close.Tick += (_, _) => { close.Stop(); testCover?.Close(); testCover?.Dispose(); testCover = null; close.Dispose(); };
                    close.Start();
                }
                else if (op == "shutdown") { Restore("restored"); File.Delete(file); ExitThread(); return; }
                File.Delete(file);
            }
            if (attached) {
                if (!Native.IsWindow(desktop) || Native.GetParent(game) != desktop) {
                    error = "桌面宿主已改变，已恢复普通窗口"; Restore("error"); return;
                }
                bool nowCovered = !testIgnoreCover && IsCovered();
                if (nowCovered != covered) { covered = nowCovered; Publish(); }
                if (bitmapPresenter != null) {
                    if (bitmapPresenter.Failure != "") throw new InvalidOperationException(bitmapPresenter.Failure);
                    if (!covered && bitmapPresenter.Presented == 0 && Environment.TickCount64 - bitmapAttachTime > 8000)
                        throw new InvalidOperationException("兼容显示未收到池塘帧，已恢复普通窗口");
                }
                PollMouse();
                if (++tick % 40 == 0) {
                    var screen = Screen.AllScreens.FirstOrDefault(s => s.DeviceName == device) ?? Screen.PrimaryScreen!;
                    if (screen.Bounds != monitor) { monitor = screen.Bounds; Position(); Publish(); }
                }
                if (bitmapPresenter != null && tick % 4 == 0) Publish();
            }
        } catch (Exception ex) {
            DumpDesktopTree("error: " + ex.Message);
            error = ex.Message; Restore("error");
        }
    }
    void Attach(JsonElement c)
    {
        if (attached) return;
        try { ownsMutex = mutex.WaitOne(0); } catch (AbandonedMutexException) { ownsMutex = true; }
        if (!ownsMutex) throw new InvalidOperationException("已有桌面池塘正在运行，请从托盘返回原窗口");
        if (SystemInformation.TerminalServerSession) throw new InvalidOperationException("远程桌面会话暂不支持桌面挂靠");
        if (c.TryGetProperty("force_fail", out var fail) && fail.GetBoolean()) throw new InvalidOperationException("测试：桌面宿主不可用");
        saved = new Snapshot { Parent = Native.GetParent(game).ToInt64(), Style = Native.GetWindowLongPtr(game, -16).ToInt64(), ExStyle = Native.GetWindowLongPtr(game, -20).ToInt64() };
        adaptationCalls.Clear(); adaptationPath = "not_started";
        testIgnoreCover = c.TryGetProperty("test_ignore_cover", out var ignoreCover) && ignoreCover.GetBoolean();
        Native.GetWindowRect(game, out var rect); saved.Rect = rect;
        Native.WINDOWPLACEMENT placement = new() { length = Marshal.SizeOf<Native.WINDOWPLACEMENT>() };
        Native.GetWindowPlacement(game, ref placement); saved.Placement = placement;
        File.WriteAllText(Path.Combine(channel, "snapshot.json"), JsonSerializer.Serialize(saved, Native.JsonOptions));
        desktop = FindDesktop(out listview);
        if (desktop == IntPtr.Zero) throw new InvalidOperationException("没有找到图标后方的桌面宿主");
        var desired = c.TryGetProperty("screen", out var s) ? s.GetInt32() : 0;
        var screens = Screen.AllScreens;
        var target = screens[Math.Clamp(desired, 0, screens.Length - 1)];
        if (c.TryGetProperty("x", out var x) && c.TryGetProperty("y", out var y)) {
            target = Screen.FromPoint(new Point(x.GetInt32() + 10, y.GetInt32() + 10));
        }
        monitor = target.Bounds; device = target.DeviceName;
        // SetParent itself does not update CHILD/POPUP flags (Win32 contract).
        Native.SetWindowLongPtr(game, -16, new IntPtr((saved.Style & ~(0x80000000L | 0x00C00000L | 0x00040000L)) | 0x40000000L));
        Native.SetWindowLongPtr(game, -20, new IntPtr((saved.ExStyle & ~0x00040000L) | 0x00000080L | 0x08000000L));
        // Godot-specific ordering used by Lively: initialize layered redirection
        // BEFORE reparenting. Applying the same bits later can succeed at the
        // API level yet leave the renderer invisible under raised Progman.
        bool forceBitmap = c.TryGetProperty("force_bitmap_proxy", out var proxyFlag) && proxyFlag.GetBoolean();
        bool forceDirect = c.TryGetProperty("force_direct", out var directFlag) && directFlag.GetBoolean();
        bool useBitmap = forceBitmap && !forceDirect;
        PrepareRaisedDesktop(useBitmap);
        if (useBitmap) {
            bitmapPresenter = new BitmapPresenter(desktop, monitor, raisedDefview);
            bitmapAttachTime = Environment.TickCount64;
        }
        Marshal.SetLastPInvokeError(0);
        Native.SetParent(game, desktop);
        int parentError = Marshal.GetLastWin32Error();
        bool parentOk = Native.GetParent(game) == desktop;
        adaptationCalls.Add(new { api = "SetParent", stage = "attach", ok = parentOk, win32_error = parentError,
            target = desktop.ToInt64().ToString(), layered_bit_at_call = (Native.GetWindowLongPtr(game, -20).ToInt64() & 0x80000L) != 0 });
        if (!parentOk) throw new InvalidOperationException("SetParent失败：" + parentError);
        attached = true; covered = false; phase = "attached"; error = "";
        Position(); OpenIconHitTest(); tray.Visible = true; hotkeys.Enable();
        leftDown = Native.Down(1); rightDown = Native.Down(2);
        Publish();
        DumpDesktopTree("attached");
    }
    // Desktop shell tree snapshot written NEXT TO THE BRIDGE EXE (never into
    // the session dir — Godot deletes it on exit). iGPU diagnosis: the attach
    // target may be the wrong WorkerW / Progman on Win11 26200, which all APIs
    // report as visible while the desktop bitmap covers us.
    void DumpDesktopTree(string reason)
    {
        try {
            var rows = new List<object>();
            var visited = new HashSet<IntPtr>();
            void Visit(IntPtr h, int depth) {
                if (h == IntPtr.Zero || depth > 16 || visited.Count >= 512 || !visited.Add(h)) return;
                Native.GetWindowRect(h, out var r);
                int cloak = 0;
                int cloakResult = Native.DwmGetWindowAttribute(h, 14, ref cloak, 4);
                rows.Add(new { hwnd = h.ToInt64().ToString(), cls = Native.Class(h), depth,
                    parent = Native.GetParent(h).ToInt64().ToString(), rect = r,
                    visible = Native.IsWindowVisible(h),
                    style_hex = Native.GetWindowLongPtr(h, -16).ToInt64().ToString("X"),
                    exstyle_hex = Native.GetWindowLongPtr(h, -20).ToInt64().ToString("X"),
                    class_style_hex = Native.GetClassLongPtr(h, -26).ToInt64().ToString("X"),
                    prev_sibling = Native.GetWindow(h, 3).ToInt64().ToString(),
                    next_sibling = Native.GetWindow(h, 2).ToInt64().ToString(),
                    dwm_cloaked = cloakResult == 0 ? (int?)cloak : null,
                    dwm_cloak_hresult = cloakResult,
                    defview = Native.FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null).ToInt64().ToString(),
                    hosts_game = h == game || Native.IsChild(h, game) });
                // EnumWindows only sees top-level windows. Raised-desktop
                // WorkerWs are CHILDREN of Progman and must be traversed too.
                var children = new HashSet<IntPtr>();
                for (var child = Native.GetWindow(h, 5); child != IntPtr.Zero && children.Count < 512 && children.Add(child); child = Native.GetWindow(child, 2))
                    Visit(child, depth + 1);
            }
            Native.EnumWindows((h, _) => {
                var cls = Native.Class(h);
                if (cls is "Progman" or "WorkerW") Visit(h, 0);
                return true;
            }, IntPtr.Zero);
            // Game window self-report: tells whether AdaptRaisedDesktop actually
            // ran (exstyle bit 0x80000), whether Z-order is below DefView, and
            // whether DWM has cloaked the window (in which case no composition
            // will ever show it regardless of style/parent).
            string prevSibling = "", nextSibling = "";
            try { prevSibling = Native.Class(Native.GetWindow(game, 3)); } catch { }
            try { nextSibling = Native.Class(Native.GetWindow(game, 2)); } catch { }
            int cloaked = 0;
            int cloakResult = Native.DwmGetWindowAttribute(game, 14, ref cloaked, 4);
            long classStyle = Native.GetClassLongPtr(game, -26).ToInt64();
            var progman = Native.FindWindow("Progman", null);
            var gameMeta = new {
                exstyle_hex = Native.GetWindowLongPtr(game, -20).ToInt64().ToString("X"),
                class_style_hex = classStyle.ToString("X"),
                layered_class_compatible = (classStyle & (0x20L | 0x40L)) == 0,
                layered_bit_set = (Native.GetWindowLongPtr(game, -20).ToInt64() & 0x00080000L) != 0,
                prev_sibling_class = prevSibling,
                next_sibling_class = nextSibling,
                dwm_cloaked = cloakResult == 0 ? (int?)cloaked : null,
                dwm_cloak_hresult = cloakResult,
                bridge_version = Program.BridgeVersion,
                adaptation_path = adaptationPath,
                adaptation_calls = adaptationCalls,
                desktop_setup = desktopSetup,
                presentation_mode = bitmapPresenter != null ? "bitmap_proxy" : "native_game_window",
                test_ignore_cover = testIgnoreCover,
                bitmap_presenter = bitmapPresenter?.Diagnostics,
                desktop_pixel_check = bitmapPresenter?.PixelEvidence(),
                progman_no_redirection = (Native.GetWindowLongPtr(progman, -20).ToInt64() & 0x00200000L) != 0,
            };
            var payload = JsonSerializer.Serialize(new { schema_version = 2, reason,
                time = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"), game_pid = gamePid,
                bridge_pid = Environment.ProcessId,
                game = game.ToInt64().ToString(), attach_target = desktop.ToInt64().ToString(),
                game_parent = Native.GetParent(game).ToInt64().ToString(), game_meta = gameMeta, windows = rows }, Native.JsonOptions);
            // Session copy belongs to this run; exe-side copy remains convenient
            // for manual collection. One unwritable destination cannot suppress the other.
            foreach (var folder in new[] { channel, AppContext.BaseDirectory }) {
                try { Directory.CreateDirectory(folder); File.WriteAllText(Path.Combine(folder, "igpu-tree.json"), payload); }
                catch { }
            }
        } catch { }
    }
    IntPtr FindDesktop(out IntPtr icons)
    {
        IntPtr progman = Native.FindWindow("Progman", null);
        icons = IntPtr.Zero;
        if (progman == IntPtr.Zero) return IntPtr.Zero;
        desktopSetup.Clear();
        object LayerState(string stage) => new { stage,
            progman = progman.ToInt64().ToString(),
            defview = Native.FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null).ToInt64().ToString(),
            child_workerw = Native.FindWindowEx(progman, IntPtr.Zero, "WorkerW", null).ToInt64().ToString(),
            progman_no_redirection = (Native.GetWindowLongPtr(progman, -20).ToInt64() & 0x00200000L) != 0 };
        desktopSetup.Add(LayerState("before_raise"));
        // Match Lively SetupDesktopLayer: one (0xD,1) request. The previous
        // extra (0xD,0) call left Intel/26200 with NO child WorkerW. Do not
        // assume final Progman style bits prove a successfully raised desktop.
        Marshal.SetLastPInvokeError(0);
        var sent = Native.SendMessageTimeout(progman, 0x052C, new IntPtr(0xD), new IntPtr(1), 2, 1000, out var reply);
        desktopSetup.Add(new { stage = "raise_request", message = "0x052C", wparam = "0xD", lparam = "1",
            send_ok = sent != IntPtr.Zero, reply = reply.ToInt64().ToString(), win32_error = Marshal.GetLastWin32Error() });
        desktopSetup.Add(LayerState("after_raise"));
        // On raised Win11 the wallpaper WorkerW is a CHILD of Progman.
        // Parent our layered surface to Progman ABOVE that WorkerW, rather
        // than treating the child WorkerW as a classic top-level host.
        if ((Native.GetWindowLongPtr(progman, -20).ToInt64() & 0x00200000L) != 0) {
            var view = Native.FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null);
            if (view == IntPtr.Zero) return IntPtr.Zero;
            icons = Native.FindWindowEx(view, IntPtr.Zero, "SysListView32", null);
            return progman;
        }
        IntPtr host = IntPtr.Zero, defview = IntPtr.Zero;
        Native.EnumWindows((top, _) => {
            var view = Native.FindWindowEx(top, IntPtr.Zero, "SHELLDLL_DefView", null);
            if (view != IntPtr.Zero) {
                defview = view;
                host = Native.FindWindowEx(IntPtr.Zero, top, "WorkerW", null);
                if (host == IntPtr.Zero) host = Native.FindWindowEx(progman, IntPtr.Zero, "WorkerW", null);
                if (host == IntPtr.Zero && top == progman) host = progman;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        if (defview != IntPtr.Zero) icons = Native.FindWindowEx(defview, IntPtr.Zero, "SysListView32", null);
        return host;
    }
    // Win11 24H2+ (26100/26200) keeps DefView and wallpaper WorkerW as
    // Progman children, unlike classic top-level WorkerWs. Per the
    // shell team's guidance, a raised-desktop wallpaper child must be
    // WS_EX_LAYERED (alpha 0xFF) and sit directly BELOW DefView in Z-order,
    // otherwise the new composition pipeline never shows it (iGPU machine:
    // APIs all report visible, desktop shows the original wallpaper).
    void PrepareRaisedDesktop(bool useBitmap)
    {
        raisedDefview = IntPtr.Zero;
        IntPtr progman = Native.FindWindow("Progman", null);
        if (desktop != progman) { adaptationPath = useBitmap ? "classic_bitmap_proxy" : "classic_workerw"; return; }
        adaptationPath = "progman_layered_preparent";
        raisedDefview = Native.FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null);
        if (raisedDefview == IntPtr.Zero) throw new InvalidOperationException("Progman没有图标层，无法设置壁纸Z序");
        if (useBitmap) {
            adaptationPath = "progman_bitmap_proxy";
            return; // Keep the GPU/CS_OWNDC window non-layered.
        }
        long parentBefore = Native.GetParent(game).ToInt64();
        Marshal.SetLastPInvokeError(0);
        var oldStyle = Native.SetWindowLongPtr(game, -20, new IntPtr(Native.GetWindowLongPtr(game, -20).ToInt64() | 0x00080000L));
        int styleError = Marshal.GetLastWin32Error();
        bool styleOk = (oldStyle != IntPtr.Zero || styleError == 0) && (Native.GetWindowLongPtr(game, -20).ToInt64() & 0x00080000L) != 0;
        adaptationCalls.Add(new { api = "SetWindowLongPtr(WS_EX_LAYERED)", stage = "before_setparent", ok = styleOk, win32_error = styleError, parent_at_call = parentBefore.ToString() });
        if (!styleOk) throw new InvalidOperationException("壁纸layered样式设置失败：" + styleError);
        Marshal.SetLastPInvokeError(0);
        bool alphaOk = Native.SetLayeredWindowAttributes(game, 0, 0xFF, 0x2);
        int alphaError = Marshal.GetLastWin32Error();
        adaptationCalls.Add(new { api = "SetLayeredWindowAttributes", stage = "before_setparent", ok = alphaOk, win32_error = alphaError, parent_at_call = Native.GetParent(game).ToInt64().ToString() });
        if (!alphaOk) throw new InvalidOperationException("壁纸透明度初始化失败：" + alphaError + "（窗口类可能与layered不兼容）");
    }
    void Position()
    {
        Native.POINT origin = new() { x = monitor.X, y = monitor.Y };
        Native.ScreenToClient(desktop, ref origin);
        // Raised Progman must never get an intermediate HWND_BOTTOM placement.
        // Resizing only updates position/Z order; do not reinitialize layering.
        var after = bitmapPresenter == null && raisedDefview != IntPtr.Zero ? raisedDefview : new IntPtr(1);
        Marshal.SetLastPInvokeError(0);
        bool positionOk = Native.SetWindowPos(game, after, origin.x, origin.y, monitor.Width, monitor.Height, 0x0030 | 0x0040);
        int positionError = Marshal.GetLastWin32Error();
        adaptationCalls.Add(new { api = bitmapPresenter == null && raisedDefview != IntPtr.Zero ? "SetWindowPos(below_DefView)" : "SetWindowPos(HWND_BOTTOM)",
            stage = "after_setparent", ok = positionOk, win32_error = positionError });
        if (!positionOk) throw new InvalidOperationException("壁纸窗口定位失败：" + positionError);
        bitmapPresenter?.Reposition(monitor);
        Native.GetWindowRect(game, out var actual);
        if (Math.Abs(actual.right - actual.left - monitor.Width) > 4 || Math.Abs(actual.bottom - actual.top - monitor.Height) > 4)
            throw new InvalidOperationException("桌面窗口尺寸不一致，可能为DPI模式不兼容");
    }
    void Restore(string reason)
    {
        if (restoring) return;
        restoring=true;
        bool resumeTimer=timer.Enabled;
        timer.Stop(); // Native parenting can pump messages; avoid reentrant Poll/Restore.
        try {
            bitmapPresenter?.Dispose(); bitmapPresenter = null;
            if (saved != null && Native.IsWindow(game)) {
                var parent = new IntPtr(saved.Parent);
                Native.SetParent(game, Native.IsWindow(parent) ? parent : IntPtr.Zero);
                Native.SetWindowLongPtr(game, -16, new IntPtr(saved.Style));
                Native.SetWindowLongPtr(game, -20, new IntPtr(saved.ExStyle));
                var r = saved.Rect;
                Native.SetWindowPos(game, IntPtr.Zero, r.left, r.top, r.right - r.left, r.bottom - r.top, 0x0020 | 0x0004 | 0x0040);
                var placement = saved.Placement;
                Native.SetWindowPlacement(game, ref placement);
                if (reason == "restored") Native.SetForegroundWindow(game);
                saved = null;
                if (Directory.Exists(channel)) File.Delete(Path.Combine(channel, "snapshot.json"));
            }
        } finally {
            attached = false; covered = false; phase = reason;
            tray.Visible = false; hotkeys.Disable(); CloseIconHitTest();
            if (ownsMutex) { mutex.ReleaseMutex(); ownsMutex = false; }
            Publish();
            restoring=false;
            if (resumeTimer) timer.Start();
        }
    }
    bool IsCovered()
    {
        var fg = Native.GetForegroundWindow();
        if (fg == game || fg == desktop || fg == Native.FindWindow("Progman", null) || Native.Class(fg) == "WorkerW") return false;
        if (!Native.GetWindowRect(fg, out var r)) return false;
        return r.left <= monitor.Left && r.top <= monitor.Top && r.right >= monitor.Right && r.bottom >= monitor.Bottom;
    }
    void PollMouse()
    {
        bool left = Native.Down(1), right = Native.Down(2);
        bool click = left && !leftDown, poke = right && !rightDown;
        leftDown = left; rightDown = right;
        if ((!click && !poke) || covered) return;
        var fg = Native.GetForegroundWindow();
        if (fg != desktop && fg != Native.FindWindow("Progman", null) && Native.Class(fg) != "WorkerW") return;
        Native.GetCursorPos(out var p);
        if (!monitor.Contains(p.x, p.y)) return;
        var at = Native.WindowFromPoint(p);
        if (at != game && at != bitmapPresenter?.Handle && at != listview && at != desktop && Native.Class(at) != "SHELLDLL_DefView") return;
        // Fail closed on icon hit-test failure; clicks on desktop icons never feed.
        if (listview != IntPtr.Zero && HitIcon(p)) return;
        var evt = JsonSerializer.Serialize(new { seq = ++eventSequence, type = click ? "feed" : "poke", x = p.x - monitor.X, y = p.y - monitor.Y });
        File.AppendAllText(Path.Combine(channel, "events.ndjson"), evt + "\n");
    }
    void OpenIconHitTest()
    {
        if (listview == IntPtr.Zero) return;
        Native.GetWindowThreadProcessId(listview, out uint pid);
        iconProcess = Native.OpenProcess(0x1038, false, pid);
        if (iconProcess != IntPtr.Zero) iconBuffer = Native.VirtualAllocEx(iconProcess, IntPtr.Zero, new UIntPtr(24), 0x3000, 0x04);
    }
    bool HitIcon(Native.POINT p)
    {
        if (iconBuffer == IntPtr.Zero) return true;
        Native.ScreenToClient(listview, ref p);
        byte[] data = new byte[24];
        BitConverter.GetBytes(p.x).CopyTo(data, 0); BitConverter.GetBytes(p.y).CopyTo(data, 4);
        if (!Native.WriteProcessMemory(iconProcess, iconBuffer, data, data.Length, out _)) return true;
        if (Native.SendMessageTimeout(listview, 0x1012, IntPtr.Zero, iconBuffer, 2, 100, out var hit) == IntPtr.Zero) return true;
        return hit.ToInt64() != -1;
    }
    void CloseIconHitTest()
    {
        if (iconBuffer != IntPtr.Zero) Native.VirtualFreeEx(iconProcess, iconBuffer, UIntPtr.Zero, 0x8000);
        if (iconProcess != IntPtr.Zero) Native.CloseHandle(iconProcess);
        iconBuffer = iconProcess = IntPtr.Zero;
    }
    void DiagnoseInput()
    {
        Native.SendMessageTimeout(listview, 0x1004, IntPtr.Zero, IntPtr.Zero, 2, 100, out var count);
        bool iconBlocked = count.ToInt64() == 0, blankAllowed = false;
        if (iconBuffer != IntPtr.Zero && count.ToInt64() > 0) {
            Native.WriteProcessMemory(iconProcess, iconBuffer, new byte[24], 24, out _);
            Native.SendMessageTimeout(listview, 0x100E, IntPtr.Zero, iconBuffer, 2, 100, out var gotRect);
            var data = new byte[24];
            if (gotRect != IntPtr.Zero && Native.ReadProcessMemory(iconProcess, iconBuffer, data, 24, out _)) {
                var p = new Native.POINT { x = (BitConverter.ToInt32(data, 0) + BitConverter.ToInt32(data, 8)) / 2, y = (BitConverter.ToInt32(data, 4) + BitConverter.ToInt32(data, 12)) / 2 };
                Native.ClientToScreen(listview, ref p);
                iconBlocked = HitIcon(p);
            }
        }
        for (int y = monitor.Top + 120; y < monitor.Bottom - 100 && !blankAllowed; y += 160)
            for (int x = monitor.Left + 120; x < monitor.Right - 100 && !blankAllowed; x += 160)
                blankAllowed = !HitIcon(new Native.POINT { x = x, y = y });
        diagnostics = new { icon_count = count.ToInt64(), icon_blocked = iconBlocked, blank_allowed = blankAllowed, style = Native.GetWindowLongPtr(game, -16).ToInt64(), ex_style = Native.GetWindowLongPtr(game, -20).ToInt64() };
        Publish();
    }
    void Publish()
    {
        // Best-effort status broadcast on a 200ms timer: ANY failure here must
        // never take the bridge down (a transient share violation on
        // status.json — UnauthorizedAccessException, not IOException — used to
        // escape the Move fallback, kill a diagnose mid-reply and flip the
        // bridge to error phase). The next tick simply retries.
        try {
            // Godot removes the session dir on exit ("尽力删除"); between its delete
            // and our final Restore->Publish there is no open handle to block it,
            // so the dir may vanish under us. Idempotent recreate keeps the
            // shutdown path from throwing DirectoryNotFoundException (user DR, iGPU machine).
            Directory.CreateDirectory(channel);
            Native.GetWindowRect(game, out var rect);
            var payload = JsonSerializer.Serialize(new { revision = ++revision, phase, attached, covered, error, hotkey = hotkeys.Registered, visible = Native.IsWindowVisible(game), host_visible = Native.IsWindowVisible(desktop), bridge_working_set_bytes = Process.GetCurrentProcess().WorkingSet64, hwnd = game.ToInt64().ToString(), parent = Native.GetParent(game).ToInt64().ToString(), host = desktop.ToInt64().ToString(), device, x = monitor.X, y = monitor.Y, width = monitor.Width, height = monitor.Height, rect, diagnostics,
                presentation_mode = bitmapPresenter != null ? "bitmap_proxy" : "native_game_window",
                frame_endpoint = bitmapPresenter?.Endpoint, bitmap_presenter = bitmapPresenter?.Diagnostics }, Native.JsonOptions);
            string temp = Path.Combine(channel, "status.tmp"), target = Path.Combine(channel, "status.json");
            File.WriteAllText(temp, payload);
            try { File.Move(temp, target, true); }
            catch (IOException) {
                // Rename-over-open needs FILE_SHARE_DELETE on every open handle;
                // Godot's reader only sets FILE_SHARE_READ|WRITE, so a concurrent
                // status.json read (or an AV/indexer scan) yields "Access denied".
                // In-place rewrite succeeds: the reader allows shared write.
                File.WriteAllText(target, payload);
                File.Delete(temp);
            }
        } catch { /* best-effort: next timer tick retries (see header comment) */ }
    }
    protected override void Dispose(bool disposing)
    {
        timer.Stop();
        testCover?.Close(); testCover?.Dispose();
        Restore("stopped"); timer.Dispose(); tray.Dispose(); trayIcon.Dispose(); hotkeys.Dispose(); mutex.Dispose();
        base.Dispose(disposing);
    }
}

internal sealed class HotkeyWindow : NativeWindow, IDisposable
{
    readonly Action restore;
    public bool Registered { get; private set; }
    public HotkeyWindow(Action action) { restore = action; CreateHandle(new CreateParams { Caption = "MoyuWallpaperBridge", Parent = new IntPtr(-3) }); }
    public void Enable() => Registered = Native.RegisterHotKey(Handle, 1, 0x4003, 0x50);
    public void Disable() { if (Registered) Native.UnregisterHotKey(Handle, 1); Registered = false; }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x0312) restore(); base.WndProc(ref m); }
    public void Dispose() { Disable(); DestroyHandle(); }
}

internal sealed class Snapshot
{
    public long Parent { get; set; }
    public long Style { get; set; }
    public long ExStyle { get; set; }
    public Native.RECT Rect { get; set; }
    public Native.WINDOWPLACEMENT Placement { get; set; }
}
internal static class Native
{
    public static readonly JsonSerializerOptions JsonOptions = new() { IncludeFields = true };
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int left, top, right, bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct WINDOWPLACEMENT { public int length, flags, showCmd; public POINT min, max; public RECT normal; }
    public delegate bool EnumProc(IntPtr hwnd, IntPtr value);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc callback, IntPtr value);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string? title);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string? title);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder name, int count);
    public static string Class(IntPtr h) { var b = new StringBuilder(128); GetClassName(h, b, b.Capacity); return b.ToString(); }
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);
    [DllImport("user32.dll")] public static extern bool IsChild(IntPtr parent, IntPtr child);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr hwnd);
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr SetParent(IntPtr child, IntPtr parent);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int index);
    [DllImport("user32.dll", EntryPoint = "GetClassLongPtrW")] public static extern IntPtr GetClassLongPtr(IntPtr h, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW", SetLastError = true)] public static extern IntPtr SetWindowLongPtr(IntPtr h, int index, IntPtr value);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr hwnd, ref WINDOWPLACEMENT placement);
    [DllImport("user32.dll")] public static extern bool SetWindowPlacement(IntPtr hwnd, ref WINDOWPLACEMENT placement);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetLayeredWindowAttributes(IntPtr hwnd, uint crKey, byte alpha, uint flags);
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr GetWindow(IntPtr hwnd, uint cmd); // 2=NEXT, 3=PREV, 4=OWNER, 5=CHILD
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, ref int pvAttribute, int cbAttribute); // 14=DWMWA_CLOAKED
    [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr hwnd, ref POINT point);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hwnd, ref POINT point);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint process);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT point);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT point);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    public static bool Down(int key) => (GetAsyncKeyState(key) & 0x8000) != 0;
    [DllImport("user32.dll", SetLastError = true)] public static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr hwnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hwnd, int id);
    [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] public static extern IntPtr VirtualAllocEx(IntPtr process, IntPtr address, UIntPtr size, uint type, uint protection);
    [DllImport("kernel32.dll")] public static extern bool VirtualFreeEx(IntPtr process, IntPtr address, UIntPtr size, uint type);
    [DllImport("kernel32.dll")] public static extern bool WriteProcessMemory(IntPtr process, IntPtr address, byte[] data, int size, out UIntPtr written);
    [DllImport("kernel32.dll")] public static extern bool ReadProcessMemory(IntPtr process, IntPtr address, byte[] data, int size, out UIntPtr read);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
}
