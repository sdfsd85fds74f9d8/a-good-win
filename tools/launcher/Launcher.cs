// A Good Win — 单文件 exe 启动器（.NET Framework 4.x，csc 编译）
// 内嵌压缩后的 src/AGoodWin.ps1，解压到临时目录后调用 Windows PowerShell 执行。
// 用法: AGoodWin.exe [status|fix|restore|help] [--nopause]
//   不带参数 = fix（一键兼容模式）
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;

namespace AGoodWin
{
    internal static class Program
    {
        private static int Main(string[] args)
        {

            string command = "fix";
            bool pause = true;
            foreach (string a in args)
            {
                string x = a.Trim().ToLowerInvariant();
                if (x == "--nopause" || x == "-nopause" || x == "/nopause") { pause = false; continue; }
                if (x == "status" || x == "fix" || x == "restore" || x == "help") { command = x; continue; }
            }

            Console.WriteLine();
            Console.WriteLine("======================================================");
            Console.WriteLine("  A Good Win - 一个 exe 让 Windows 更美观快捷");
            Console.WriteLine("  WinRust x PecoFence 玻璃栅栏兼容工具  v0.1.1");
            Console.WriteLine("======================================================");
            Console.WriteLine();
            Console.WriteLine("[A Good Win] 命令: " + command);
            if (command == "fix") { Console.WriteLine("[A Good Win] 一键兼容模式：卸载 rust-explorer -> 安装 rust-explorer-app -> 重启 PecoFence -> Win+E 热键桥"); }
            Console.WriteLine();

            string tmp = Path.Combine(Path.GetTempPath(), "AGoodWin-" + Guid.NewGuid().ToString("N") + ".ps1");
            string tmpHotkey = Path.Combine(Path.GetTempPath(), "AGoodWin-" + Guid.NewGuid().ToString("N") + ".WinEHotkey.cs");
            try
            {
                using (Stream rs = Assembly.GetExecutingAssembly().GetManifestResourceStream("AGoodWin.ps1.gz"))
                {
                    if (rs == null)
                    {
                        Console.WriteLine("[错误] 内嵌脚本资源缺失，请重新下载 exe。");
                        return 2;
                    }
                    using (GZipStream gz = new GZipStream(rs, CompressionMode.Decompress))
                    using (FileStream fs = File.Create(tmp))
                    {
                        gz.CopyTo(fs);
                    }
                }
                // 内嵌的 Win+E 热键桥源码（fix 时用系统自带 csc.exe 按需编译到 %LOCALAPPDATA%\AGoodWin）
                using (Stream hs = Assembly.GetExecutingAssembly().GetManifestResourceStream("WinEHotkey.cs"))
                {
                    if (hs != null)
                    {
                        using (FileStream hf = File.Create(tmpHotkey)) { hs.CopyTo(hf); }
                        Environment.SetEnvironmentVariable("AGOODWIN_HOTKEY_SRC", tmpHotkey);
                    }
                }
                Environment.SetEnvironmentVariable("AGOODWIN_HOME", AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\'));

                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + tmp + "\" " + command;
                psi.UseShellExecute = false;
                Process p = Process.Start(psi);
                p.WaitForExit();
                int code = p.ExitCode;
                Console.WriteLine();
                if (code == 0) { Console.WriteLine("[A Good Win] 完成。"); }
                else { Console.WriteLine("[A Good Win] 已结束，退出码 " + code + "。"); }
                return code;
            }
            catch (Exception ex)
            {
                Console.WriteLine("[错误] " + ex.Message);
                return 1;
            }
            finally
            {
                try { if (File.Exists(tmp)) File.Delete(tmp); } catch { }
                try { if (File.Exists(tmpHotkey)) File.Delete(tmpHotkey); } catch { }
                if (pause)
                {
                    Console.WriteLine();
                    Console.WriteLine("按任意键关闭窗口...");
                    try { Console.ReadKey(true); } catch { }
                }
            }
        }
    }
}
