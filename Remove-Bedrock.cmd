@echo off
rem Bedrock full removal: double-click it and confirm the administrator prompt.
rem Undoes the account changes the installer made, removes the protection, deletes its folders and checks the internet.
rem Build-AegisRelease.ps1 puts Remove-Protection.ps1 in place of the marker below; this template alone does not run.
set "BEDROCK_SELF=%~f0"
fltmc >nul 2>&1 || (powershell -NoProfile -Command "Start-Process -FilePath $env:BEDROCK_SELF -Verb RunAs" & exit /b)
for %%P in (1 2 3) do powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = [IO.File]::ReadAllText($env:BEDROCK_SELF); & ([scriptblock]::Create(($s -split ('#==' + 'PART=='))[%%P]))"
echo.
pause
exit /b
#==PART==
# 1. Accounts: put back what the installer's account step changed (account-split.json), never touch other accounts
$ErrorActionPreference = 'Continue'
Write-Host "==> Putting the accounts back..." -ForegroundColor Cyan
$f = "$env:ProgramData\AegisRoot\account-split.json"
if (-not (Test-Path -LiteralPath $f)) { Write-Host "    [i] No account changes recorded." -ForegroundColor Gray; return }
$r = Get-Content -Raw -LiteralPath $f | ConvertFrom-Json
$daily = [string]$r.daily
if ($daily -and (Get-LocalUser -Name $daily -ErrorAction SilentlyContinue)) {
    try { Add-LocalGroupMember -SID "S-1-5-32-544" -Member $daily -ErrorAction Stop } catch [Microsoft.PowerShell.Commands.MemberExistsException] { }
    catch { Write-Host "    [!] Could not make '$daily' an administrator: $($_.Exception.Message)" -ForegroundColor Yellow }
}
# ADSI IsMember: Get-LocalGroupMember fails on any orphaned SID in the group; the group name is localised, so it comes from its SID
$dailyAdmin = $false
try { $g = (New-Object Security.Principal.SecurityIdentifier "S-1-5-32-544").Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
      $dailyAdmin = [bool]([ADSI]"WinNT://$env:COMPUTERNAME/$g,group").Invoke("IsMember", "WinNT://$env:COMPUTERNAME/$daily") } catch { }
if (-not $dailyAdmin) { Write-Host "    [!] '$daily' is not an administrator, so the installer's admin accounts stay (never leave this PC without one)." -ForegroundColor Yellow; return }
Write-Host "    [+] '$daily' is an administrator again (from its next sign-in)." -ForegroundColor Green
foreach ($a in @($r.created)) {
    if (-not $a -or -not (Get-LocalUser -Name $a -ErrorAction SilentlyContinue)) { continue }
    if ($a -eq $env:USERNAME) { Write-Host "    [i] '$a' runs this removal: delete it later as '$daily' (Settings > Accounts > Other users)." -ForegroundColor Gray; continue }
    try { Remove-LocalUser -Name $a -ErrorAction Stop; Write-Host "    [+] Removed account '$a'." -ForegroundColor Green }
    catch { Write-Host "    [!] Could not remove '$a': $($_.Exception.Message)" -ForegroundColor Yellow }
}
#==PART==
<#
.SYNOPSIS
    AegisRoot - Clean Rollback & Removal Script (Requires Administrator).
.DESCRIPTION
    Reverts all 4 native Windows 11 protection layers configured by Install-Protection.ps1:
      1. Restores original DNS adapter settings (or resets to DHCP)
      2. Removes all 'AegisRoot' Windows Filtering Platform firewall rules
      3. Removes machine-wide HKLM Browser Policies for Chrome, Edge, Brave, and Firefox
      4. Removes the managed AegisRoot block from C:\Windows\System32\drivers\etc\hosts and flushes DNS
    and stops the NSFW file screener, releases every file it still holds, resets C:\AegisTorrents.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# 0. Privilege Verification
# ---------------------------------------------------------------------------
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[!] ERROR: Remove-Protection.ps1 must be run from an Administrator PowerShell prompt." -ForegroundColor Red
    exit 1
}

$StateDir = "$env:ProgramData\AegisRoot"
$BackupFile = Join-Path $StateDir "network-backup.json"
$HostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"

function Write-Step {
    param([string]$Message)
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Invoke-AegisNative {
    # Runs a native tool with all output discarded and returns its exit code. Windows PowerShell 5.1 turns redirected
    # native stderr into a terminating error under $ErrorActionPreference='Stop', so this is the ONLY place that redirects it.
    param([Parameter(Mandatory)][string]$FilePath, [string[]]$Arguments = @())
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $FilePath @Arguments 2>&1 | Out-Null
        return $LASTEXITCODE
    } catch {
        return -1
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

# Every step is idempotent and isolated: one failing step must never leave the machine half-removed
$Script:RemovalWarnings = 0
function Write-RemovalWarning {
    param([string]$Step, $ErrorRecord)
    $Script:RemovalWarnings++
    Write-Host "    [!] $Step failed: $($ErrorRecord.Exception.Message) - continuing." -ForegroundColor Yellow
}

# ---------------------------------------------------------------------------
# 1. Remove Self-Healing SYSTEM Scheduled Task & Kernel Firewall Rules
# ---------------------------------------------------------------------------
Write-Step "Removing AegisRoot Self-Healing Tasks, Watchdogs & Kernel Firewall Rules..."
foreach ($taskName in @("AegisRoot-Enforcer", "AegisRoot-ProfileWatchdog", "AegisRoot-VisionShield", "AegisRoot-FileGuard", "AegisRoot-TitleGuard", "AegisRoot-Curfew", "AegisRoot-TwoTabLimit", "AegisRoot-Geofence")) {
    try {
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
            Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
            Write-Host "    [+] Removed scheduled task '$taskName'." -ForegroundColor Green
        }
    } catch { Write-RemovalWarning "Removing task '$taskName'" $_ }
}
# Any other AegisRoot task an older or half-finished install left behind
foreach ($t in @(Get-ScheduledTask -TaskName "AegisRoot*" -ErrorAction SilentlyContinue)) {
    try { Stop-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue; Unregister-ScheduledTask -InputObject $t -Confirm:$false -ErrorAction Stop; Write-Host "    [+] Removed scheduled task '$($t.TaskName)'." -ForegroundColor Green }
    catch { Write-RemovalWarning "Removing task '$($t.TaskName)'" $_ }
}
# The home lockout (geofence) locks Location services on by policy; give the switch back (the device setting itself stays as it is)
Remove-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name LetAppsAccessLocation -ErrorAction SilentlyContinue

if ((Invoke-AegisNative -FilePath "reagentc.exe" -Arguments @("/enable")) -eq 0) {
    Write-Host "    [+] Re-enabled Windows Recovery Environment." -ForegroundColor Green
} else {
    Write-Host "    [!] reagentc /enable did not succeed - run it manually if WinRE is needed." -ForegroundColor Yellow
}

try {
    # Terminate any running Watch-ChromeProfile background watchdog processes
    $pidFile = Join-Path $StateDir "watchdog.pid"
    if (Test-Path $pidFile) {
        $wPid = Get-Content -Path $pidFile -Raw -ErrorAction SilentlyContinue
        if ($wPid) {
            Stop-Process -Id ([int]$wPid.Trim()) -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -Path $pidFile -Force -ErrorAction SilentlyContinue
    }
    Get-CimInstance Win32_Process -Filter "name = 'powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match "Watch-ChromeProfile\.ps1" } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    # Stop the user-session VisionShield / file guard instances launched from the public dir
    Get-CimInstance Win32_Process -Filter "Name LIKE 'python%'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'AegisRoot-Public' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
} catch { Write-RemovalWarning "Stopping watchdog processes" $_ }

# NSFW file screener: stop it, give back every file it still holds, reset the torrent screening folder (its data stays), drop its vault folder
try {
    Get-Process -Name "aegis-screener" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    $screenerDir = Join-Path $StateDir "screener"
    $heldList = Join-Path $screenerDir "held.txt"
    $released = 0
    if (Test-Path -LiteralPath $heldList) {
        # In-process DACL reset, ~1 ms a file, same result as icacls /reset (explicit ACEs gone, inheritance back). One icacls process
        # per file took ~90 ms: 99,805 held files after a whole-PC crawl made a 2.5-hour removal (2026-11-23). A new FileSecurity
        # per file: Persist clears the object's "modified" flags, so a reused one writes nothing after the first file.
        $heldPaths = [System.IO.File]::ReadAllLines($heldList)
        Write-Host "    Unlocking up to $($heldPaths.Count) file(s) the screener held (about 1 minute per 30,000)..."
        foreach ($p in $heldPaths) {
            if (-not $p -or -not (Test-Path -LiteralPath $p)) { continue }
            if ($released -gt 0 -and $released % 5000 -eq 0) { Write-Host "      $released unlocked" }
            $open = New-Object System.Security.AccessControl.FileSecurity; $open.SetAccessRuleProtection($false, $false)
            try { if ($PSVersionTable.PSEdition -eq 'Core') { [System.IO.FileSystemAclExtensions]::SetAccessControl([IO.FileInfo]$p, $open) } else { [IO.File]::SetAccessControl($p, $open) } }
            catch { & icacls.exe $p /reset /C /Q | Out-Null }
            $released++
        }
    }
    # The screener's log goes with its folder: list what it deleted, so the owner knows (file names and reasons only)
    $scrLog = Join-Path $screenerDir "screener.log"
    $gone = @(if (Test-Path -LiteralPath $scrLog) { Get-Content -LiteralPath $scrLog -ErrorAction SilentlyContinue | Where-Object { $_ -match ' DELETED ' } | Select-Object -Last 200 })
    if ($gone.Count) { Write-Host "    Files the screener deleted (last $($gone.Count)):"; foreach ($g in $gone) { Write-Host "      $g" } }
    if (Test-Path -LiteralPath "C:\AegisTorrents") { & icacls.exe "C:\AegisTorrents" /reset /T /C /Q | Out-Null }
    if (Test-Path -LiteralPath $screenerDir) { Remove-Item -LiteralPath $screenerDir -Recurse -Force -ErrorAction Stop }
    Remove-Item -LiteralPath "$env:ProgramData\AegisRoot-Public\screener-status.json" -Force -ErrorAction SilentlyContinue
    Write-Host "    [+] File screener stopped and removed; released $released held file(s); C:\AegisTorrents permissions reset (data kept)." -ForegroundColor Green
} catch { Write-RemovalWarning "Removing the file screener" $_ }

try {
    $PublicDir = "$env:ProgramData\AegisRoot-Public"
    if (Test-Path $PublicDir) {
        Remove-Item -Path $PublicDir -Recurse -Force -ErrorAction Stop
        Write-Host "    [+] Removed public status & VisionShield dir $PublicDir." -ForegroundColor Green
    }
} catch { Write-RemovalWarning "Removing $PublicDir" $_ }

try {
    $rules = @(@(Get-NetFirewallRule -Group @("AegisRoot", "AegisRoot-UserAllow") -ErrorAction SilentlyContinue) + @(Get-NetFirewallRule -DisplayName "AegisRoot*" -ErrorAction SilentlyContinue) | Sort-Object Name -Unique)
    if ($rules.Count -gt 0) {
        $rules | Remove-NetFirewallRule -ErrorAction Stop
        Write-Host "    [+] Removed $($rules.Count) AegisRoot firewall rules." -ForegroundColor Green
    } else {
        Write-Host "    [i] No AegisRoot firewall rules found." -ForegroundColor Gray
    }
} catch { Write-RemovalWarning "Removing firewall rules" $_ }

# ---------------------------------------------------------------------------
# 2. Restore Layer 1: Network Adapter DNS & DoH Settings to Unrestricted DHCP
# ---------------------------------------------------------------------------
Write-Step "Resetting Network Adapter DNS & DoH Settings to Unrestricted Automatic (DHCP)..."
try {
    # Every adapter, hidden and disconnected ones too: one left on 127.0.0.1 (Windows 10 proxy, removed below) has no DNS at all
    foreach ($adapter in @(Get-NetAdapter -IncludeHidden -ErrorAction Stop)) {
        try {
            Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -ResetServerAddresses -ErrorAction SilentlyContinue
            $ifaceGuid = $adapter.InterfaceGuid
            foreach ($dohKey in @(
                "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$ifaceGuid\DohInterfaceSettings\Doh",
                "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$ifaceGuid\DohInterfaceSettings\Doh6"
            )) {
                if (Test-Path $dohKey) {
                    Remove-Item -Path $dohKey -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            Write-Host "    [+] Reset DNS to unrestricted automatic (DHCP) on adapter '$($adapter.Name)'" -ForegroundColor Green
        } catch { Write-RemovalWarning "Resetting DNS on adapter '$($adapter.Name)'" $_ }
    }
} catch { Write-RemovalWarning "Enumerating network adapters" $_ }

Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters" -Name "EnableAutoDoh" -ErrorAction SilentlyContinue
if (Get-Command Remove-DnsClientDohServerAddress -ErrorAction SilentlyContinue) {
    foreach ($ip in @("1.1.1.3", "1.0.0.3", "185.228.168.10", "185.228.169.11", "2606:4700:4700::1113", "2606:4700:4700::1003", "2a0d:2a00:1::1", "2a0d:2a00:2::1")) {
        try { Remove-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue } catch { Write-RemovalWarning "Removing DoH template $ip" $_ }
    }
}

# Windows 10 DoH proxy (Install-Protection Layer 1): service and its vault folder
if (Get-Service -Name "dnscrypt-proxy" -ErrorAction SilentlyContinue) {
    try {
        Stop-Service -Name "dnscrypt-proxy" -Force -ErrorAction SilentlyContinue
        & sc.exe delete "dnscrypt-proxy" | Out-Null
        Write-Host "    [+] Removed the Windows 10 DoH proxy service" -ForegroundColor Green
    } catch { Write-RemovalWarning "Removing the DoH proxy service" $_ }
}
Remove-Item -Path (Join-Path $StateDir "dnscrypt") -Recurse -Force -ErrorAction SilentlyContinue

if (Test-Path $BackupFile) {
    Remove-Item -Path $BackupFile -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------------------
# 3. Remove Layer 3: Machine-Wide Browser Policies (HKLM)
# ---------------------------------------------------------------------------
Write-Step "Removing Machine-Wide Browser Policies (HKLM)..."

$ChromiumPaths = @(
    "HKLM:\SOFTWARE\Policies\Google\Chrome",
    "HKLM:\SOFTWARE\Policies\Microsoft\Edge",
    "HKLM:\SOFTWARE\Policies\BraveSoftware\Brave",
    "HKLM:\SOFTWARE\Policies\Chromium"
)

# Dead placeholder-enrollment keys an early build wrote
foreach ($k in @("HKLM:\SOFTWARE\Microsoft\Enrollments\FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF", "HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts\FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")) {
    if (Test-Path $k) { Remove-Item -Path $k -Recurse -Force -ErrorAction SilentlyContinue }
}

foreach ($regPath in ($ChromiumPaths + "HKLM:\SOFTWARE\Policies\Mozilla\Firefox")) {
    try {
        if (Test-Path $regPath) {
            Remove-Item -Path $regPath -Recurse -Force -ErrorAction Stop
            Write-Host "    [+] Completely removed HKLM policy key $regPath" -ForegroundColor Green
        }
    } catch { Write-RemovalWarning "Removing $regPath" $_ }
}

# Restore NTFS ACLs on all Chrome profiles & extension folders (locale-independent: no takeown /D prompts)
$ChromeUserDataDirs = Get-ChildItem "C:\Users\*\AppData\Local\Google\Chrome\User Data" -Directory -ErrorAction SilentlyContinue
foreach ($userDataDir in $ChromeUserDataDirs) {
    try {
        $profiles = Get-ChildItem -Path $userDataDir.FullName -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match "^(Default|Profile \d+|Guest Profile)$" }
        foreach ($p in $profiles) {
            $null = Invoke-AegisNative -FilePath "icacls.exe" -Arguments @($p.FullName, "/setowner", "*S-1-5-32-544", "/T", "/C", "/Q")
            $null = Invoke-AegisNative -FilePath "icacls.exe" -Arguments @($p.FullName, "/reset", "/T", "/C", "/Q")
        }
        Write-Host "    [+] Restored standard permissions on all Chrome profiles in $($userDataDir.FullName)" -ForegroundColor Green
    } catch { Write-RemovalWarning "Restoring Chrome profile ACLs in $($userDataDir.FullName)" $_ }
}

# Clean Kernel Image File Execution Options (IFEO) locks: AegisRootManaged entries plus any systray.exe redirect
# (Nuclear Focus and legacy queue blocks carry no AegisRootManaged marker but must not survive removal)
try {
    $ifeoBase = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options"
    Get-ChildItem -Path $ifeoBase -ErrorAction SilentlyContinue | ForEach-Object {
        $prop = Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue
        if ($prop -and ($prop.AegisRootManaged -eq 1 -or $prop.Debugger -eq "systray.exe")) {
            Remove-ItemProperty -Path $_.PSPath -Name "Debugger" -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path $_.PSPath -Name "AegisRootManaged" -ErrorAction SilentlyContinue
        }
    }
    Write-Host "    [+] Restored execution permissions for non-Chrome browsers, video downloaders & torrent clients." -ForegroundColor Green
} catch { Write-RemovalWarning "Cleaning IFEO locks" $_ }

# ---------------------------------------------------------------------------
# 4. Restore Layer 4: Clean Managed Block from System 'hosts' File
# ---------------------------------------------------------------------------
Write-Step "Cleaning AegisRoot Managed Section from System hosts file..."
$StartMarker = "# >>> AEGISROOT PROTECTION START >>>"
$EndMarker   = "# <<< AEGISROOT PROTECTION END <<<"

try {
    $null = Invoke-AegisNative -FilePath "icacls.exe" -Arguments @($HostsPath, "/reset")
    $rawHosts = $null
    for ($attempt = 1; $attempt -le 10; $attempt++) {
        try {
            $rawHosts = [System.IO.File]::ReadAllText($HostsPath, [System.Text.Encoding]::ASCII)
            break
        } catch {
            Start-Sleep -Milliseconds 250
        }
    }
    if ($rawHosts) {
        $pattern = "(?s)\r?\n?$([regex]::Escape($StartMarker)).*?$([regex]::Escape($EndMarker))\r?\n?"
        $cleanedHosts = [regex]::Replace($rawHosts, $pattern, "").TrimEnd() + "`r`n"
        for ($attempt = 1; $attempt -le 10; $attempt++) {
            try {
                [System.IO.File]::WriteAllText($HostsPath, $cleanedHosts, [System.Text.Encoding]::ASCII)
                break
            } catch {
                if ($attempt -eq 10) { throw }
                Start-Sleep -Milliseconds 250
            }
        }
        Write-Host "    [+] Removed AegisRoot block from $HostsPath and restored default ACLs." -ForegroundColor Green
    }
} catch { Write-RemovalWarning "Cleaning the hosts file" $_ }

try {
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    $null = Invoke-AegisNative -FilePath "ipconfig.exe" -Arguments @("/flushdns")
    Write-Host "    [+] Flushed DNS resolver cache." -ForegroundColor Green
} catch { Write-RemovalWarning "Flushing DNS cache" $_ }

# Restart Chrome so it drops the removed HKLM SafeSearch & URLBlocklist policies immediately
try {
    $chromeProcs = Get-Process -Name "chrome" -ErrorAction SilentlyContinue
    if ($chromeProcs) {
        $hadWindow = ($chromeProcs | Where-Object { $_.MainWindowHandle -ne 0 }).Count -gt 0
        $exePath   = ($chromeProcs | Where-Object { $_.Path } | Select-Object -First 1).Path
        Stop-Process -Name "chrome" -Force -ErrorAction SilentlyContinue
        Write-Host "    [+] Closed Google Chrome to clear cached policies" -ForegroundColor Green
        if ($hadWindow -and $exePath) {
            Start-Sleep -Seconds 1
            Start-Process "explorer.exe" -ArgumentList "`"$exePath`"" -ErrorAction SilentlyContinue
            Write-Host "    [+] Re-opened Google Chrome (completely unrestricted)" -ForegroundColor Green
        }
    }
} catch { Write-RemovalWarning "Restarting Chrome" $_ }

if ($Script:RemovalWarnings -gt 0) {
    Write-Host "`n=========================================================================" -ForegroundColor Yellow
    Write-Host " [!] REMOVAL FINISHED WITH $($Script:RemovalWarnings) WARNING(S) - re-run this script (every step is idempotent)" -ForegroundColor Yellow
    Write-Host "=========================================================================" -ForegroundColor Yellow
    exit 1
}
Write-Host "`n=========================================================================" -ForegroundColor Green
Write-Host " [OK] AEGISROOT PROTECTION CLEANLY REMOVED AND ORIGINAL SETTINGS RESTORED" -ForegroundColor Green
Write-Host "=========================================================================" -ForegroundColor Green
#==PART==
# 3. Folders, then a check that the internet works again
$ErrorActionPreference = 'Continue'
Write-Host "`n==> Deleting the Bedrock folders..." -ForegroundColor Cyan
foreach ($d in "$env:ProgramData\AegisRoot", "$env:ProgramData\AegisRoot-Public") {
    if (-not (Test-Path -LiteralPath $d)) { continue }
    & icacls.exe $d /setowner "*S-1-5-32-544" /T /C /Q 2>&1 | Out-Null
    & icacls.exe $d /reset /T /C /Q 2>&1 | Out-Null
    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $d) { Write-Host "    [!] $d is still there (a file in use): run this file again after a restart." -ForegroundColor Yellow }
    else { Write-Host "    [+] Deleted $d" -ForegroundColor Green }
}
Write-Host "`n==> Internet check..." -ForegroundColor Cyan
& ipconfig.exe /flushdns | Out-Null
$code = & "$env:SystemRoot\System32\curl.exe" -s -o NUL -w "%{http_code}" --max-time 15 "https://www.google.com/" 2>$null
if ($code -match '^[1-5]\d\d$') { Write-Host "    [OK] Internet works. Restart the PC to finish." -ForegroundColor Green }
else { Write-Host "    [!] No internet yet. Restart the PC; if it still fails, run this file once more." -ForegroundColor Yellow }
