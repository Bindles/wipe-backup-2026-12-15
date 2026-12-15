# Find which process locks a file, using the Windows Restart Manager API.
param([Parameter(Mandatory=$true)][string]$Path)
$code = @"
using System;
using System.Runtime.InteropServices;
public static class RM {
  [StructLayout(LayoutKind.Sequential)] public struct FILETIME { public uint dwLowDateTime; public uint dwHighDateTime; }
  [StructLayout(LayoutKind.Sequential)] public struct RM_UNIQUE_PROCESS { public int dwProcessId; public FILETIME ProcessStartTime; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct RM_PROCESS_INFO {
    public RM_UNIQUE_PROCESS Process;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string strAppName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string strServiceShortName;
    public int ApplicationType;
    public uint AppStatus;
    public uint TSSessionId;
    [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
  }
  [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)] static extern int RmStartSession(out uint h, int flags, string key);
  [DllImport("rstrtmgr.dll")] static extern int RmEndSession(uint h);
  [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)] static extern int RmRegisterResources(uint h, uint nFiles, string[] files, uint nApps, RM_UNIQUE_PROCESS[] apps, uint nServices, string[] services);
  [DllImport("rstrtmgr.dll")] static extern int RmGetList(uint h, out uint needed, ref uint count, [In, Out] RM_PROCESS_INFO[] infos, ref uint reasons);
  public static string Who(string path) {
    uint session; string key = Guid.NewGuid().ToString();
    int r = RmStartSession(out session, 0, key);
    if (r != 0) return "RmStartSession failed " + r;
    try {
      r = RmRegisterResources(session, 1, new string[] { path }, 0, null, 0, null);
      if (r != 0) return "RmRegisterResources failed " + r;
      uint needed = 0, count = 0, reasons = 0;
      RM_PROCESS_INFO[] infos = null;
      r = RmGetList(session, out needed, ref count, infos, ref reasons);
      if (r == 234) { count = needed; infos = new RM_PROCESS_INFO[count]; r = RmGetList(session, out needed, ref count, infos, ref reasons); }
      if (r != 0) return "RmGetList failed " + r;
      if (count == 0) return "no lock found (count 0)";
      var sb = new System.Text.StringBuilder();
      for (int i = 0; i < count; i++) sb.AppendLine("PID " + infos[i].Process.dwProcessId + " app=" + infos[i].strAppName + " type=" + infos[i].ApplicationType);
      return sb.ToString();
    } finally { RmEndSession(session); }
  }
}
"@
Add-Type -TypeDefinition $code
"Lock holders for $Path"
[RM]::Who($Path)
