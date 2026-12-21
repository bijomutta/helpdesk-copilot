# Runs health-check-windows.ps1 against fake Windows data (tests/mocks-windows.ps1)
# so the logic can be tested on any machine, including Linux CI runners.
# Usage: pwsh -NoProfile -File tests/test-windows.ps1

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$script = Join-Path $root "Windows/health-check-windows.ps1"
$mock = Join-Path $root "tests/mocks-windows.ps1"
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("hcw-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
$script:Passed = 0; $script:Failed = 0
$pwshExe = (Get-Process -Id $PID).Path

function Invoke-Hc($Vars, $ExtraArgs) {
    # Clear earlier scenario values, then set this scenario's values.
    Get-ChildItem env: | Where-Object { $_.Name -like "M_*" } | ForEach-Object { Remove-Item ("env:" + $_.Name) }
    foreach ($k in $Vars.Keys) { Set-Item -Path ("env:" + $k) -Value $Vars[$k] }
    $env:HC_ALLOW_NON_WINDOWS = "1"; $env:HC_MOCK_FILE = $mock
    $report = Join-Path $tmp "report.html"
    $allArgs = @("-NoProfile", "-File", $script, "-Output", $report) + $ExtraArgs
    $out = (& $pwshExe @allArgs 2>&1 | Out-String)
    return New-Object PSObject -Property @{ Out = $out; Code = $LASTEXITCODE; Report = $report }
}

function Expect($Description, $Pattern, $Text) {
    if ($Text -match $Pattern) { $script:Passed++ } else { $script:Failed++; Write-Host "FAILED: $Description (expected: $Pattern)" }
}

$r = Invoke-Hc @{} @()
Expect "healthy PC passes"            "0 failed"                                   $r.Out
Expect "healthy PC exit code 0"       "^0$"                                        ([string]$r.Code)
Expect "Windows 11 25H2 supported"    "\[OK  \] Windows version: Microsoft Windows 11 Pro 25H2 \(build 26200.7462\)" $r.Out
Expect "uptime in days"               "\[OK  \] Uptime: 2 days"                    $r.Out
Expect "CPU percent"                  "\[OK  \] CPU load: 12% busy on 8 logical"   $r.Out
Expect "memory percent"               "\[OK  \] Memory: 40% free of 16.0 GB"       $r.Out
Expect "disk space"                   "\[OK  \] Disk space: C: 80.0 GB free"       $r.Out
Expect "battery wear"                 "holds 92% of its original charge"          $r.Out
Expect "network ok"                   "\[OK  \] Network: Connected, router 192.168.1.1 responds" $r.Out
Expect "top processes, no _Total"     "msedge 6.0%; Teams 3.0%; explorer 1.0%"     $r.Out
Expect "report written"               "Report saved"                               $r.Out
Expect "HTML has a table"             "<table>"                                    (Get-Content $r.Report -Raw)

$r = Invoke-Hc @{ M_BUILD = "26100"; M_DISPLAY = "24H2" } @()
Expect "24H2 Pro out of support"      "\[WARN\] Windows version: .*24H2"           $r.Out
$r = Invoke-Hc @{ M_BUILD = "26100"; M_DISPLAY = "24H2"; M_CAPTION = "Microsoft Windows 11 Enterprise" } @()
Expect "24H2 Enterprise supported"    "\[OK  \] Windows version: .*Enterprise 24H2" $r.Out
$r = Invoke-Hc @{ M_BUILD = "19045"; M_DISPLAY = "22H2"; M_CAPTION = "Microsoft Windows 10 Pro" } @()
Expect "Windows 10 flagged"           "\[WARN\] Windows version: Microsoft Windows 10 Pro" $r.Out
$r = Invoke-Hc @{ M_BUILD = "7601"; M_DISPLAY = "none"; M_CAPTION = "Microsoft Windows 7 Professional" } @()
Expect "Windows 7 flagged"            "\[WARN\] Windows version: Microsoft Windows 7 Professional \(build 7601.7462\)" $r.Out
$r = Invoke-Hc @{ M_CAPTION = "Microsoft Windows 10 Enterprise LTSC"; M_BUILD = "19044" } @()
Expect "LTSC is info"                 "\[INFO\] Windows version: .*LTSC"           $r.Out

$r = Invoke-Hc @{ M_UPDAYS = "41"; M_CPU = "95"; M_MEMFREE = "8"; M_DISKFREE_GB = "3"; M_DISKHEALTH = "Unhealthy"; M_BATT_HEALTH = "45" } @()
Expect "long uptime fails"            "\[FAIL\] Uptime: 41 days"                   $r.Out
Expect "high CPU fails"               "\[FAIL\] CPU load: 95%"                     $r.Out
Expect "low memory fails"             "\[FAIL\] Memory: 8% free"                   $r.Out
Expect "low disk fails"               "\[FAIL\] Disk space: C: 3.0 GB"             $r.Out
Expect "unhealthy disk fails"         "\[FAIL\] Disk health: Unhealthy"            $r.Out
Expect "worn battery fails"           "\[FAIL\] Battery: .*45%"                    $r.Out
Expect "failures give exit code 2"    "^2$"                                        ([string]$r.Code)

$r = Invoke-Hc @{ M_UPDAYS = "10"; M_CPU = "80"; M_MEMFREE = "15"; M_DISKFREE_GB = "18"; M_BATT_HEALTH = "70"; M_REBOOT = "1"; M_UPDATE_DAYS = "60" } @()
Expect "uptime warning"               "\[WARN\] Uptime: 10 days"                   $r.Out
Expect "CPU warning"                  "\[WARN\] CPU load: 80%"                     $r.Out
Expect "memory warning"               "\[WARN\] Memory: 15% free"                  $r.Out
Expect "disk warning"                 "\[WARN\] Disk space"                        $r.Out
Expect "battery wear warning"         "\[WARN\] Battery"                           $r.Out
Expect "pending restart warning"      "\[WARN\] Pending restart"                   $r.Out
Expect "old updates warning"          "\[WARN\] Last update installed: .*60 days ago" $r.Out

$r = Invoke-Hc @{ M_PING = "0" } @()
Expect "VPN/no-ping still passes"     "\[OK  \] Network: .*ignores ping"           $r.Out
$r = Invoke-Hc @{ M_PING = "0"; M_HTTP = "0" } @()
Expect "no internet fails"            "\[FAIL\] Internet"                          $r.Out
Expect "router + no internet warns"   "\[WARN\] Network"                           $r.Out
$r = Invoke-Hc @{ M_HTTP_BODY = "<html>Hotel login</html>" } @()
Expect "captive portal detected"      "\[WARN\] Internet: A different page"        $r.Out
$r = Invoke-Hc @{ M_NODNS = "1" } @()
Expect "DNS failure"                  "\[FAIL\] DNS lookup"                        $r.Out
$r = Invoke-Hc @{ M_NOGW = "1"; M_DESKTOP = "1" } @()
Expect "no gateway fails"             "\[FAIL\] Network: No default gateway"       $r.Out
Expect "desktop has no battery"       "No battery \(desktop PC\)"                  $r.Out

$r = Invoke-Hc @{} @("-Offline")
if ($r.Out -match "DNS lookup") { $script:Failed++; Write-Host "FAILED: -Offline still ran network checks" } else { $script:Passed++ }
$r = Invoke-Hc @{} @("-Updates")
Expect "-Updates lists updates"       "\[WARN\] Software updates: 2 update"        $r.Out
$r = Invoke-Hc @{ M_CAPTION = "<script>x</script>" } @("-Offline")
Expect "HTML is escaped"              "&lt;script&gt;"                             (Get-Content $r.Report -Raw)

Remove-Item -Recurse -Force $tmp
Write-Host "$($script:Passed) passed, $($script:Failed) failed"
if ($script:Failed -gt 0) { exit 1 }
exit 0
