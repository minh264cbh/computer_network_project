Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
}
"@

$ws = "C:\Program Files\Wireshark\Wireshark.exe"
$capDir = "D:\2026.1\Computer_Networks\network project\vpnlab\captures"
$outDir = "D:\2026.1\Computer_Networks\network project\slides\hinh"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$jobs = @(
    @{ pcap = "baseline_outer.pcap"; filter = "ip.len == 1024"; out = "ws_real_baseline.png" },
    @{ pcap = "wg_outer.pcap";       filter = "wg.type == 4 && ip.len == 1084"; out = "ws_real_wg.png" },
    @{ pcap = "ipsec_outer.pcap";    filter = "esp && ip.len == 1080"; out = "ws_real_ipsec.png" },
    @{ pcap = "nat_ipsec_natt.pcap"; filter = "udp.port == 4500 && ip.len == 1088"; out = "ws_real_natt.png" },
    @{ pcap = "mtu_pmtud_icmp.pcap"; filter = "icmp.type == 3 && icmp.code == 4"; out = "ws_real_pmtud.png" },
    @{ pcap = "sec_dns_leak.pcap";   filter = "dns"; out = "ws_real_dns_leak.png" },
    @{ pcap = "sec_dns_tunnel.pcap"; filter = "wg.type == 4"; out = "ws_real_dns_tunnel.png" }
)

foreach ($j in $jobs) {
    $pcapPath = Join-Path $capDir $j.pcap
    $outPath  = Join-Path $outDir $j.out
    $proc = Start-Process -FilePath $ws -ArgumentList @("-r", "`"$pcapPath`"", "-Y", "`"$($j.filter)`"") -PassThru

    $hwnd = [IntPtr]::Zero
    for ($k = 0; $k -lt 40; $k++) {
        Start-Sleep -Milliseconds 300
        $proc.Refresh()
        if ($proc.MainWindowHandle -ne [IntPtr]::Zero) {
            $hwnd = $proc.MainWindowHandle
            break
        }
    }
    if ($hwnd -eq [IntPtr]::Zero) {
        Write-Warning "No window for $($j.pcap)"
        $proc | Stop-Process -Force -ErrorAction SilentlyContinue
        continue
    }

    # Maximize Wireshark window and wait for Qt panes to finish rendering
    [Win32]::ShowWindow($hwnd, 3) | Out-Null
    [Win32]::SetForegroundWindow($hwnd) | Out-Null
    Start-Sleep -Milliseconds 1800

    $rect = New-Object Win32+RECT
    [Win32]::GetWindowRect($hwnd, [ref]$rect) | Out-Null
    $w = $rect.Right - $rect.Left
    $h = $rect.Bottom - $rect.Top
    if ($w -gt 100 -and $h -gt 100) {
        $bmp = New-Object System.Drawing.Bitmap($w, $h)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $hdc = $g.GetHdc()
        # PW_RENDERFULLCONTENT (2) captures only the Wireshark window cleanly without overlapping apps
        [Win32]::PrintWindow($hwnd, $hdc, 2) | Out-Null
        $g.ReleaseHdc($hdc)
        $bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose()
        $bmp.Dispose()
        Write-Host "Captured $outPath ($w x $h)"
    }
    $proc | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 400
}
