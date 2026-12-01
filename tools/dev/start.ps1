# Start one copy of the game from a TEST copy of the game folder, in a small muted window, with a forced role.
#   start.ps1 -Exe <test copy exe> -Suffix <save profile suffix> -Role host|friend|idle -Name <link name> -Io <console folder, '' = io>
#             -WinX <left> -WinY <top> -ResX <w> -ResY <h> -PidFile <file> [-Extra "NAME=value NAME2=value"]
# Without -Exe: the lead's test copy, <ML_TEST_ROOT>\_ml_test (the environment or tools\dev\local.env).
param([string]$Exe = '', [string]$Suffix = 'Coop',
      [string]$Role = 'idle', [string]$Name = '', [string]$Io = '', [int]$WinX = 1920, [int]$WinY = 30, [int]$ResX = 960, [int]$ResY = 540,
      [string]$PidFile = '', [string]$Extra = '')
if (-not $Exe) {
    . (Join-Path $PSScriptRoot 'local_env.ps1')
    $t = Get-MLTestCopy
    if (-not $t) { "no -Exe and no ML_TEST_ROOT: $MLSetupHint"; exit 1 }
    $Exe = Join-Path $t 'ManorLords\Binaries\Win64\ManorLords-Win64-Shipping.exe'
}
if ($Exe -like '*SteamLibrary*') { 'REFUSED: this script only starts test copies, never the real install'; exit 1 }
if ($Exe -like '*\steamapps\*' -or $Exe -like '*/steamapps/*') { 'REFUSED: this script only starts test copies, never the real install (a steamapps folder)'; exit 1 }
if ($Suffix -notlike 'Coop*') { 'REFUSED: the save profile suffix must start with Coop (never the real saves)'; exit 1 }
# (lane 86, round 9) A FRIEND'S OWN SETTINGS FOLDER: a friend copy runs with -saveddirsuffix=<Suffix>f<n> (n from its
# name friend<n>, else 1). Only its Config is its own (the key settings among them: lane 86 r8c, a friend's reload wrote
# its settings over the host's while both used Saved_<Suffix>). Its SaveGames and Crashes are directory links
# (junctions) to the host's, so a friend loads the host's saves by name as before and its crash records lie where every
# check counts them ($SAVES/Crashes). Its Config starts, once, as a copy of the clean base profile's settings
# (Saved_Coop: tutorials off, the frame cap, no key override). A link is only made from and to a folder named
# Saved_Coop*; nothing is ever deleted here. When a link cannot be made the friend shares the host's folder as before
# (said). ML_SHARED_PROFILE=1: the old way for every friend.
if ($Role -eq 'friend' -and $env:ML_SHARED_PROFILE -ne '1') {
    $fn = if ($Name -match '^friend(\d+)$') { $Matches[1] } else { '1' }
    $root = Join-Path $env:LOCALAPPDATA 'ManorLords'
    $hostDir = Join-Path $root "Saved_$Suffix"
    $own = "${Suffix}f$fn"
    $dir = Join-Path $root "Saved_$own"
    $okLinks = ((Split-Path $hostDir -Leaf) -like 'Saved_Coop*') -and ((Split-Path $dir -Leaf) -like 'Saved_Coop*')
    if ($okLinks) {
        foreach ($d in @($dir, (Join-Path $hostDir 'SaveGames'), (Join-Path $hostDir 'Crashes'))) { if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
        foreach ($sub in 'SaveGames', 'Crashes') {
            $link = Join-Path $dir $sub
            $item = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
            if (-not $item) { try { New-Item -ItemType Junction -Path $link -Target (Join-Path $hostDir $sub) -ErrorAction Stop | Out-Null } catch { $okLinks = $false } }
            elseif (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $okLinks = $false }   # a real folder there: left alone
        }
        $cfgDir = Join-Path $dir 'Config\Windows'
        $cfg = Join-Path $cfgDir 'UserSettings.ini'
        if ($okLinks -and -not (Test-Path -LiteralPath $cfg)) {
            if (-not (Test-Path -LiteralPath $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir | Out-Null }
            $base = Join-Path $root 'Saved_Coop\Config\Windows\UserSettings.ini'
            if (Test-Path -LiteralPath $base) { Copy-Item -LiteralPath $base -Destination $cfg }
        }
    }
    if ($okLinks) { $Suffix = $own } else { "friend: its own settings folder (Saved_$own) could not be set up: it shares the host's folder" }
}
$set = @{}
if ($Role -ne 'idle') { $set['COOP_ROLE'] = $Role }
if ($Name) { $set['COOP_NAME'] = $Name }
if ($Io) { $set['COOP_IO'] = $Io }
$set['COOP_STEAM'] = 'off'
foreach ($pair in ($Extra -split '\s+')) { if ($pair -match '^([A-Z_0-9]+)=(.*)$') { $set[$Matches[1]] = $Matches[2] } }
foreach ($k in 'COOP_ROLE', 'COOP_NAME', 'COOP_IO', 'COOP_STEAM', 'COOP_TEST_REPAIR', 'COOP_LINKDIR') { Remove-Item "Env:$k" -ErrorAction SilentlyContinue }
foreach ($k in $set.Keys) { Set-Item "Env:$k" $set[$k] }
# the window in front right now (the user's own work, or his own running game): a new copy takes the focus when its
# window opens, so a hidden watcher puts this window back in front for the next 90 s (focus_back.ps1)
$prevFg = 0
try {
    Add-Type -Namespace MLStart -Name Fg -MemberDefinition '[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();' -ErrorAction Stop
    $prevFg = [MLStart.Fg]::GetForegroundWindow().ToInt64()
} catch { $prevFg = 0 }
$p = Start-Process $Exe -ArgumentList '-windowed', "-ResX=$ResX", "-ResY=$ResY", "-WinX=$WinX", "-WinY=$WinY", '-nosound', "-saveddirsuffix=$Suffix" -PassThru
foreach ($k in $set.Keys) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue }
# ML_NO_FOCUS_BACK=1 (set by a run that uses the real mouse or keyboard on its copies, while the user is away): no
# watcher, because it would take the focus away from a copy that was just clicked and the next key would land elsewhere
if ($prevFg -ne 0 -and $p -and $env:ML_NO_FOCUS_BACK -ne '1') {
    Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'focus_back.ps1')`"", '-NewPid', $p.Id, '-Prev', $prevFg | Out-Null
}
"$Role pid $($p.Id)"
if ($PidFile) { $p.Id | Set-Content $PidFile }
