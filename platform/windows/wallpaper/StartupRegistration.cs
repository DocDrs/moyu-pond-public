using Microsoft.Win32;
using System;
using System.IO;
using System.Text;
using System.Text.Json;

// Explicit current-user registration only. This entry point never touches Explorer,
// StartupApproved, machine-wide registry keys, or unrelated Run values.
internal static class StartupRegistration
{
    internal const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    internal const string ValueName = "MoyuPond";
    internal const int MaxRunCommandChars = 260;
    internal const string PermissionNote = "启动登记已核查；Windows 任务管理器或系统策略仍可能禁止启动，需在登录时验收。";

    internal sealed record Entry(bool Exists, string Command, bool IsString = true);
    internal interface IStore
    {
        Entry Read();
        void Write(string command);
        void Delete();
    }
    internal sealed record Reply(bool ok, string mode, bool registered, string reason, string command,
        bool conflict = false, string system_startup_permission = "unknown");

    private sealed class CurrentUserStore : IStore
    {
        public Entry Read()
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey, false);
            if (key == null) return new Entry(false, "");
            object? value = key.GetValue(ValueName, null, RegistryValueOptions.DoNotExpandEnvironmentNames);
            if (value == null) return new Entry(false, "");
            bool isString = key.GetValueKind(ValueName) == RegistryValueKind.String && value is string;
            return new Entry(true, value as string ?? "", isString);
        }
        public void Write(string command)
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey, true)
                ?? throw new IOException("无法打开当前用户的启动登记。");
            key.SetValue(ValueName, command, RegistryValueKind.String);
            key.Flush();
        }
        public void Delete()
        {
            // Do not create a key when turning startup off, and never delete the key itself.
            using var key = Registry.CurrentUser.OpenSubKey(RunKey, true);
            key?.DeleteValue(ValueName, false);
            key?.Flush();
        }
    }

    internal static int Run(string[] args)
    {
        if (args.Length != 5) return 2;
        Reply reply;
        try
        {
            if (!Path.IsPathFullyQualified(args[4])) throw new ArgumentException("响应文件必须使用完整路径。");
            if (!OperatingSystem.IsWindows()) throw new PlatformNotSupportedException("仅 Windows 导出版本支持启动登记。");
            if (args[1] != "inspect" && args[1] != "apply") throw new ArgumentException("未知启动登记操作。");
            if (!ValidMode(args[3])) throw new ArgumentException("未知启动模式。");
            string suppliedPath = args[2].Replace('/', '\\'); // Godot uses forward slashes on Windows too.
            ValidatePathText(suppliedPath);
            string executable = Path.GetFullPath(suppliedPath);
            if (args[1] == "apply" && args[3] != "off") BuildCommand(executable, args[3]);
            if (!File.Exists(executable)) throw new FileNotFoundException("游戏程序不存在，请使用完整的导出目录。", executable);
            reply = Process(new CurrentUserStore(), args[1], executable, args[3]);
        }
        catch (Exception error)
        {
            reply = new Reply(false, "unknown", false, "无法核实或更改启动登记：" + error.Message, "");
        }
        try
        {
            // The caller supplies a unique response path in its private temporary directory.
            // A response becomes visible only after serialization and flush complete.
            if (!Path.IsPathFullyQualified(args[4])) return 2;
            string response = Path.GetFullPath(args[4]);
            string temp = response + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    byte[] bytes = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(reply));
                    stream.Write(bytes, 0, bytes.Length);
                    stream.Flush(true);
                }
                File.Move(temp, response, true);
            }
            finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        catch { return 2; } // No readable response must never be interpreted as success.
        return reply.ok ? 0 : 1;
    }

    internal static bool ValidMode(string mode) => mode is "off" or "window" or "wallpaper";

    internal static void ValidatePathText(string executable)
    {
        // No command text, embedded quotes, controls, device paths or relative executables.
        if (string.IsNullOrEmpty(executable) || executable.IndexOfAny(new[] { '"', '\0', '\r', '\n', '<', '>', '|', '?', '*' }) >= 0)
            throw new ArgumentException("游戏路径含有不支持的字符。");
        foreach (char c in executable) if (char.IsControl(c)) throw new ArgumentException("游戏路径含有控制字符。");
        bool drive = executable.Length > 3 && ((executable[0] >= 'A' && executable[0] <= 'Z') || (executable[0] >= 'a' && executable[0] <= 'z')) && executable[1] == ':' && executable[2] == '\\';
        bool unc = executable.StartsWith(@"\\", StringComparison.Ordinal) && !executable.StartsWith(@"\\.\", StringComparison.Ordinal)
            && !executable.StartsWith(@"\\?\", StringComparison.Ordinal) && executable.Substring(2).Split('\\').Length >= 3;
        if ((drive && executable.Substring(2).Contains(':')) || (unc && executable.Contains(':')))
            throw new ArgumentException("游戏路径不能是替代数据流。");
        if ((!drive && !unc) || !executable.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
            throw new ArgumentException("请选择完整的 Windows 游戏 EXE 路径。");
    }

    internal static string BuildCommand(string executable, string mode)
    {
        executable = executable.Replace('/', '\\');
        ValidatePathText(executable);
        if (mode is not ("window" or "wallpaper")) throw new ArgumentException("该模式没有启动命令。");
        // Windows executable paths cannot contain quotes and an EXE path cannot end in
        // a backslash, so one quoted argv[0] is sufficient. No shell interprets this.
        string command = "\"" + executable + "\"" + (mode == "wallpaper" ? " -- --wallpaper" : "");
        if (command.Length > MaxRunCommandChars)
            throw new ArgumentException("启动命令超过 Windows Run 的 260 字符限制，请缩短安装路径。");
        return command;
    }

    internal static bool MatchesCommand(string command, string executable, string mode)
    {
        string quoted = "\"" + executable + "\"";
        string suffix = mode == "wallpaper" ? " -- --wallpaper" : "";
        return command.Length == quoted.Length + suffix.Length
            && command.StartsWith(quoted, StringComparison.OrdinalIgnoreCase)
            && command.Substring(quoted.Length) == suffix;
    }

    internal static Reply Inspect(Entry entry, string executable)
    {
        if (!entry.Exists) return new Reply(true, "off", false, "当前用户没有本游戏的启动登记。", "");
        foreach (string mode in new[] { "window", "wallpaper" })
            if (entry.IsString && MatchesCommand(entry.Command, executable, mode))
                return entry.Command.Length <= MaxRunCommandChars
                    ? new Reply(true, mode, true, PermissionNote, entry.Command)
                    : new Reply(false, mode, true, "现有启动命令超过 Windows Run 的 260 字符限制；请关闭该登记并缩短安装路径。", entry.Command);
        return new Reply(false, "unknown", true,
            "同名启动登记不是当前游戏副本的标准命令，未覆盖或移除。请检查原安装目录或 Windows 启动项。", entry.Command, true);
    }

    internal static Reply Process(IStore store, string action, string executable, string mode)
    {
        executable = executable.Replace('/', '\\');
        try
        {
            ValidatePathText(executable);
            if (action is not ("inspect" or "apply") || !ValidMode(mode))
                return new Reply(false, "unknown", false, "未知启动登记请求。", "");
            string desired = action == "apply" && mode != "off" ? BuildCommand(executable, mode) : "";
            Entry before = store.Read();
            Reply initial = Inspect(before, executable);
            if (action == "inspect" || initial.conflict || (!initial.ok && mode != "off")) return initial;
            if (initial.mode == mode) return initial; // Repeated saves are no-ops.
            // Recheck before a mutation so a detected external change is never overwritten.
            if (store.Read() != before)
                return new Reply(false, "unknown", before.Exists, "启动登记已被其它程序更改，请刷新后再试。", before.Command, true);
            if (mode == "off") store.Delete();
            else store.Write(desired);
            Reply after = Inspect(store.Read(), executable);
            if (!after.ok || after.mode != mode)
                return new Reply(false, after.mode, after.registered, "启动登记写入后的核查不一致；尚未确认成功。" + after.reason, after.command, after.conflict);
            return after;
        }
        catch (Exception error)
        {
            // Re-read when possible: a failed/uncertain write may still have changed state.
            try
            {
                Reply actual = Inspect(store.Read(), executable);
                return actual with { ok = false, reason = "启动登记操作失败；请检查实际状态后重试。" + error.Message };
            }
            catch { return new Reply(false, "unknown", false, "无法读取启动登记，实际状态未知：" + error.Message, ""); }
        }
    }
}
