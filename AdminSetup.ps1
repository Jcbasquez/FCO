# Makes Forever Claude Overlay always start as administrator, with no Windows prompt each time.
# How: a Windows scheduled task "FCO Admin" (runs FCO.exe with highest rights, only when FCO asks for it,
# never by itself). FCO started the normal way hands over to this task. Needs to run as administrator once.
#   AdminSetup.ps1           create / update the task
#   AdminSetup.ps1 -Remove   delete it (FCO then starts normally again)
param([switch]$Remove)
$ErrorActionPreference = 'Stop'
$name = 'FCO Admin'
try {
    if ($Remove) {
        Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
        exit 0
    }
    $exe = Join-Path $PSScriptRoot 'FCO.exe'
    $action = New-ScheduledTaskAction -Execute $exe -Argument '"FCO.ahk" --fromtask' -WorkingDirectory $PSScriptRoot
    $who = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $principal = New-ScheduledTaskPrincipal -UserId $who -LogonType Interactive -RunLevel Highest
    # no time limit (default would stop FCO after 3 days), normal priority (default is below normal), runs on battery
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -Priority 4
    Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings `
        -Description 'Starts Forever Claude Overlay as administrator when FCO asks (no prompt). Remove: FCO > Settings > General.' -Force | Out-Null
    exit 0
} catch {
    exit 1
}
