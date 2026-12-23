// A Good Win — Win+E 热键桥（WinRust 兼容模式）
// 作用：WinRust 兼容模式下桌面外壳仍是 explorer.exe，Win+E 会打开 Windows 资源管理器；
//       本程序用 WH_KEYBOARD_LL 低级键盘钩子拦截 Win+E，改为启动 WinRust 的
//       rs-files.exe（rust-explorer-app 文件管理器，标签页 / 不抢外壳，PecoFence 不受影响）。
// 编译：系统自带 .NET Framework 4.x 的 csc.exe，/target:winexe（无控制台窗口，常驻托盘外）
// 用法：AGoodWinHotkey.exe [--exe <rs-files.exe 路径>] [--log <日志路径>]
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace AGoodWin
{
    internal static class WinEHotkey
    {
        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_KEYUP = 0x0101;
        private const int WM_SYSKEYDOWN = 0x0104;
        private const int WM_SYSKEYUP = 0x0105;
        private const int VK_E = 0x45;
        private const int VK_LWIN = 0x5B;
        private const int VK_RWIN = 0x5C;
        private const int VK_CONTROL = 0x11;
        private const int VK_MENU = 0x12;   // Alt
        private const int VK_SHIFT = 0x10;

        private delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        private struct KBDLLHOOKSTRUCT
        {
            public uint vkCode;
            public uint scanCode;
            public uint flags;
            public uint time;
            public UIntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MSG
        {
            public IntPtr hwnd;
            public uint message;
            public UIntPtr wParam;
            public IntPtr lParam;
            public uint time;
            public int ptX;
            public int ptY;
        }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnhookWindowsHookEx(IntPtr hhk);
        [DllImport("user32.dll")]
        private static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr GetModuleHandle(string lpModuleName);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint wMsgFilterMin, uint wMsgFilterMax);
        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
        [DllImport("user32.dll")]
        private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")]
        private static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
        [DllImport("kernel32.dll")]
        private static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")]
        private static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

        private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        private static LowLevelKeyboardProc _proc;
        private static IntPtr _hook = IntPtr.Zero;
        private static string _targetExe;
        private static string _logPath;
        private static bool _eDown;       // 已拦截的 Win+E 正按住 E
        private static bool _winDown;     // 内部记录 Win 键按下（避免回调里 GetAsyncKeyState 状态滞后）
        private static bool _winSwallow;  // 已接管组合键：吞掉 Win 的抬起，避免开始菜单弹出
        private static bool _debug;
        private static int _fired;

        private static void Log(string msg)
        {
            try
            {
                if (string.IsNullOrEmpty(_logPath)) return;
                string dir = Path.GetDirectoryName(_logPath);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                FileInfo fi = new FileInfo(_logPath);
                if (fi.Exists && fi.Length > 64 * 1024) fi.Delete();
                File.AppendAllText(_logPath, "[" + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "] " + msg + "\r\n", Encoding.UTF8);
            }
            catch { }
        }

        private static bool Down(int vk)
        {
            return (GetAsyncKeyState(vk) & 0x8000) != 0;
        }

        private static bool TryFindTarget(out string path)
        {
            string[] cands = new string[]
            {
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"winrust-files\rs-files.exe"),
                @"C:\Program Files\winrust-files\rs-files.exe",
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"winrust-files\rs-files.exe")
            };
            foreach (string c in cands)
            {
                if (File.Exists(c)) { path = c; return true; }
            }
            path = null;
            return false;
        }

        // 已有 RustExplorer 窗口时直接聚焦，避免每次 Win+E 都新开一个进程窗口
        private static bool TryFocusExisting()
        {
            IntPtr found = IntPtr.Zero;
            EnumWindows((h, l) =>
            {
                var cn = new StringBuilder(256);
                GetClassName(h, cn, 256);
                if (cn.ToString() == "RustExplorer") { found = h; return false; }
                return true;
            }, IntPtr.Zero);
            if (found == IntPtr.Zero) return false;
            ShowWindow(found, 9); // SW_RESTORE
            uint fgPid;
            uint fgThread = GetWindowThreadProcessId(GetForegroundWindow(), out fgPid);
            uint cur = GetCurrentThreadId();
            AttachThreadInput(cur, fgThread, true);
            SetForegroundWindow(found);
            AttachThreadInput(cur, fgThread, false);
            return true;
        }

        private static void Launch()
        {
            string exe = _targetExe;
            if (string.IsNullOrEmpty(exe) || !File.Exists(exe))
            {
                if (!TryFindTarget(out exe)) { Log("未找到 rs-files.exe，放行 Win+E"); return; }
                _targetExe = exe;
            }
            try
            {
                if (TryFocusExisting())
                {
                    Log("Win+E 已拦截 -> 聚焦现有 RustExplorer 窗口");
                    return;
                }
                int n = Interlocked.Increment(ref _fired);
                ProcessStartInfo psi = new ProcessStartInfo(exe);
                psi.Arguments = "shell:MyComputerFolder";   // 与 Win+E 原生行为一致：打开「此电脑」
                psi.UseShellExecute = false;
                psi.WorkingDirectory = Path.GetDirectoryName(exe);
                Process.Start(psi);
                Log("Win+E 已拦截 -> 启动 " + exe + " shell:MyComputerFolder（第 " + n + " 次）");
            }
            catch (Exception ex)
            {
                Log("启动失败: " + ex.Message);
            }
        }

        private static IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam)
        {
            if (nCode >= 0)
            {
                KBDLLHOOKSTRUCT k = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));
                int vk = (int)k.vkCode;
                int msg = wParam.ToInt32();
                bool down = (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN);
                bool up = (msg == WM_KEYUP || msg == WM_SYSKEYUP);

                if (_debug) Log("key vk=0x" + vk.ToString("X2") + " msg=0x" + msg.ToString("X") + " win=" + Down(VK_LWIN) + " swallow=" + _winSwallow + " eDown=" + _eDown);

                if (vk == VK_LWIN || vk == VK_RWIN)
                {
                    if (down) _winDown = true;
                    else if (up)
                    {
                        bool other = (vk == VK_LWIN) ? Down(VK_RWIN) : Down(VK_LWIN);
                        if (!other) _winDown = false;
                    }
                    if (_winSwallow)
                    {
                        if (up)
                        {
                            bool other = (vk == VK_LWIN) ? Down(VK_RWIN) : Down(VK_LWIN);
                            if (!other) _winSwallow = false;
                        }
                        return (IntPtr)1;   // 吞掉 Win 键（含抬起），不让开始菜单被触发
                    }
                }

                if (vk == VK_E)
                {
                    bool win = _winSwallow || _winDown || Down(VK_LWIN) || Down(VK_RWIN);
                    bool ctrl = Down(VK_CONTROL);
                    bool alt = Down(VK_MENU);
                    bool shift = Down(VK_SHIFT);
                    if (down && win && !ctrl && !alt && !shift)
                    {
                        if (!_eDown)
                        {
                            _eDown = true;
                            _winSwallow = true;
                            ThreadPool.QueueUserWorkItem(delegate { Launch(); });
                        }
                        return (IntPtr)1;   // 吞掉，不让 explorer.exe 打开资源管理器
                    }
                    if (up && _eDown)
                    {
                        _eDown = false;
                        return (IntPtr)1;
                    }
                }
            }
            return CallNextHookEx(_hook, nCode, wParam, lParam);
        }

        private static int Main(string[] args)
        {
            bool createdNew;
            using (Mutex mutex = new Mutex(true, "Local\\AGoodWinHotkey", out createdNew))
            {
                if (!createdNew) return 0;   // 已有实例在跑

                _logPath = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    @"AGoodWin\hotkey.log");
                for (int i = 0; i < args.Length; i++)
                {
                    if (args[i] == "--exe" && i + 1 < args.Length) { _targetExe = args[++i]; }
                    else if (args[i] == "--log" && i + 1 < args.Length) { _logPath = args[++i]; }
                    else if (args[i] == "--debug") { _debug = true; }
                }
                if (string.IsNullOrEmpty(_targetExe)) { TryFindTarget(out _targetExe); }

                _proc = HookProc;
                _hook = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(null), 0);
                if (_hook == IntPtr.Zero)
                {
                    Log("SetWindowsHookEx 失败，Win32Error=" + Marshal.GetLastWin32Error());
                    return 3;
                }
                Log("Win+E 热键桥已启动，目标=" + (_targetExe ?? "(未找到)"));

                MSG msg;
                while (GetMessage(out msg, IntPtr.Zero, 0, 0) > 0) { }
                UnhookWindowsHookEx(_hook);
                return 0;
            }
        }
    }
}