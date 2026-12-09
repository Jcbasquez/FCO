# Takes a screenshot for Claude Link: the main screen, or with -WoW just the WoW window.
# Saves to a temp name first, then renames, so Claude never opens a half-written picture.
param([Parameter(Mandatory)][string]$Out, [switch]$WoW)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Name Win -Namespace JB -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
public struct RECT { public int L, T, R, B; }
'@
[JB.Win]::SetProcessDPIAware() | Out-Null
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
if ($WoW) {
    $p = Get-Process Wow -ErrorAction SilentlyContinue | Where-Object MainWindowHandle -ne 0 | Select-Object -First 1
    $r = New-Object JB.Win+RECT
    if ($p -and [JB.Win]::GetWindowRect($p.MainWindowHandle, [ref]$r) -and ($r.R - $r.L) -gt 100) {
        $b = New-Object System.Drawing.Rectangle $r.L, $r.T, ($r.R - $r.L), ($r.B - $r.T)
    }
}
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$gfx = [System.Drawing.Graphics]::FromImage($bmp)
$gfx.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$tmp = "$Out.part"
$bmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
$gfx.Dispose(); $bmp.Dispose()
Move-Item -LiteralPath $tmp -Destination $Out -Force
# where on the screen the photo was taken, so FCO can draw Claude's marks in the right place
Set-Content "$Out.rect" "$($b.X) $($b.Y) $($b.Width) $($b.Height)"
