using System;
using System.Diagnostics;
using System.IO;

// Windows GUI subsystem entry point: no console is allocated for this launcher.
// The scheduled task retains its existing interactive, limited user token.
internal static class DesktopMaintenanceLauncher
{
    private static string QuotePath(string path)
    {
        // Windows file names cannot contain quotes. Inputs are file paths, not
        // directories, so a trailing separator is invalid.
        if (!Path.IsPathRooted(path) || path.IndexOf('"') >= 0 ||
            path.EndsWith("\\", StringComparison.Ordinal) ||
            path.EndsWith("/", StringComparison.Ordinal))
            throw new ArgumentException("Invalid maintenance file path.");
        return "\"" + path + "\"";
    }

    private static int Main(string[] args)
    {
        try
        {
            if (args.Length != 2 && args.Length != 3)
                return 2;
            if (!String.Equals(Path.GetFileName(args[0]), "pwsh.exe", StringComparison.OrdinalIgnoreCase))
                return 2;
            string script = Path.GetFileName(args[1]);
            bool credential = String.Equals(script, "invoke-desktop-credential-maintenance.ps1", StringComparison.OrdinalIgnoreCase);
            bool general = String.Equals(script, "invoke-desktop-maintenance.ps1", StringComparison.OrdinalIgnoreCase);
            if (!(credential && args.Length == 2) && !(general && args.Length == 3))
                return 2;
            foreach (string path in args)
            {
                QuotePath(path);
                if (!File.Exists(path))
                    return 2;
            }
            string arguments = "-NoProfile -NonInteractive -File " + QuotePath(args[1]);
            if (general)
                arguments += " -Configuration " + QuotePath(args[2]);

            var start = new ProcessStartInfo
            {
                FileName = args[0],
                Arguments = arguments,
                UseShellExecute = false,
                CreateNoWindow = true,
                WorkingDirectory = Path.GetDirectoryName(args[1])
            };
            using (Process child = Process.Start(start))
            {
                if (child == null)
                    return 1;
                child.WaitForExit();
                return child.ExitCode;
            }
        }
        catch (Exception)
        {
            // No secrets or exception details are emitted from the launcher.
            // Task Scheduler records the non-zero result.
            return 1;
        }
    }
}
