# health-check-windows.ps1
# A simple health check for a Windows PC, for IT service desk work.
# Author: Bijo Joseph (helpdesk-copilot project, MIT licence)
#
# What it does:
#   Checks the Windows version, uptime, CPU load, memory, disk space,
#   battery, pending restart and internet connection. Each check prints
#   PASS, WARN or FAIL. The results are also saved to a text file on the
#   Desktop so a technician can attach it to a ticket.
#
# How to run it:
#   Double-click health-check-windows.cmd, or in PowerShell type:
#   powershell -ExecutionPolicy Bypass -File .\health-check-windows.ps1
#
# Works on Windows 8 and later (PowerShell 3 or newer, including PowerShell 7).
# It only reads information. It does not change anything on the PC
# and it does not need admin rights.


# ---------------------------------------------------------------
# Settings
# ---------------------------------------------------------------

# The report file: saved on the Desktop with the computer name and today's date.
$ComputerName = $env:COMPUTERNAME
$Desktop = [Environment]::GetFolderPath("Desktop")
$ReportFile = "$Desktop\health-report-$ComputerName-$(Get-Date -Format yyyy-MM-dd).txt"

# If there is no Desktop folder (for example on a server), save it here instead.
if (-not (Test-Path $Desktop)) {
    $ReportFile = "health-report-$ComputerName-$(Get-Date -Format yyyy-MM-dd).txt"
}

# Counters for the summary at the end.
$PassCount = 0
$WarnCount = 0
$FailCount = 0


# ---------------------------------------------------------------
# Helper function: Report
# Prints one result line on screen and adds it to the report file.
#   $Status = PASS, WARN, FAIL or INFO
#   $Name   = name of the check
#   $Found  = what was found
# ---------------------------------------------------------------
function Report($Status, $Name, $Found) {
    $Line = "[$Status] ${Name}: $Found"

    # Pick a colour for the screen: green, yellow, red or grey.
    $Colour = "Gray"
    if ($Status -eq "PASS") { $Colour = "Green" }
    if ($Status -eq "WARN") { $Colour = "Yellow" }
    if ($Status -eq "FAIL") { $Colour = "Red" }

    Write-Host $Line -ForegroundColor $Colour
    Add-Content -Path $ReportFile -Value $Line

    # Add one to the matching counter. "script:" means the counter
    # outside this function, not a new copy inside it.
    if ($Status -eq "PASS") { $script:PassCount++ }
    if ($Status -eq "WARN") { $script:WarnCount++ }
    if ($Status -eq "FAIL") { $script:FailCount++ }
}


# ---------------------------------------------------------------
# Start the report
# ---------------------------------------------------------------
Set-Content -Path $ReportFile -Value "Windows health check for $ComputerName"
Add-Content -Path $ReportFile -Value "Date: $(Get-Date)"
Add-Content -Path $ReportFile -Value ""

Write-Host "Windows health check for $ComputerName"
Write-Host "---------------------------------------"

# Get-CimInstance reads system information from Windows (WMI).
# We read the operating system details once and reuse them below.
$OS = Get-CimInstance Win32_OperatingSystem


# ---------------------------------------------------------------
# Check 1: Windows version
# Windows 11 has build number 22000 or higher. Windows 10 and older
# no longer get free security updates, so they get a warning.
# ---------------------------------------------------------------
$Build = [int]$OS.BuildNumber

if ($Build -ge 22000) {
    Report "PASS" "Windows version" "$($OS.Caption) (build $Build)"
} else {
    Report "WARN" "Windows version" "$($OS.Caption) (build $Build) is out of support, plan an upgrade"
}


# ---------------------------------------------------------------
# Check 2: Uptime (days since the last restart)
# LastBootUpTime is the date and time Windows last started.
# ---------------------------------------------------------------
$UptimeDays = [int]((Get-Date) - $OS.LastBootUpTime).TotalDays

if ($UptimeDays -ge 30) {
    Report "FAIL" "Uptime" "$UptimeDays days, restart the PC"
} elseif ($UptimeDays -ge 7) {
    Report "WARN" "Uptime" "$UptimeDays days, a restart is recommended"
} else {
    Report "PASS" "Uptime" "$UptimeDays days"
}


# ---------------------------------------------------------------
# Check 3: CPU load
# LoadPercentage is how busy the processor is right now (0 to 100).
# Measure-Object averages it in case the PC has more than one processor.
# ---------------------------------------------------------------
$CpuLoad = [int](Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average

if ($CpuLoad -ge 90) {
    Report "FAIL" "CPU load" "$CpuLoad% busy, check Task Manager"
} elseif ($CpuLoad -ge 75) {
    Report "WARN" "CPU load" "$CpuLoad% busy"
} else {
    Report "PASS" "CPU load" "$CpuLoad% busy"
}


# ---------------------------------------------------------------
# Check 4: Memory
# Windows gives total and free memory in kilobytes.
# Free memory divided by total memory, times 100, gives the free percentage.
# ---------------------------------------------------------------
$MemFree = [int]($OS.FreePhysicalMemory / $OS.TotalVisibleMemorySize * 100)

if ($MemFree -le 10) {
    Report "FAIL" "Memory" "only $MemFree% free, close some apps"
} elseif ($MemFree -le 20) {
    Report "WARN" "Memory" "$MemFree% free"
} else {
    Report "PASS" "Memory" "$MemFree% free"
}


# ---------------------------------------------------------------
# Check 5: Disk space on the Windows drive (usually C:)
# Size and FreeSpace are in bytes; dividing by 1GB turns them into gigabytes.
# ---------------------------------------------------------------
$Disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
$DiskUsed = [int](($Disk.Size - $Disk.FreeSpace) / $Disk.Size * 100)
$DiskFreeGB = [math]::Round($Disk.FreeSpace / 1GB, 1)

if ($DiskUsed -ge 95) {
    Report "FAIL" "Disk space" "$DiskUsed% used, only $DiskFreeGB GB free"
} elseif ($DiskUsed -ge 85) {
    Report "WARN" "Disk space" "$DiskUsed% used, $DiskFreeGB GB free"
} else {
    Report "PASS" "Disk space" "$DiskUsed% used, $DiskFreeGB GB free"
}


# ---------------------------------------------------------------
# Check 6: Battery
# Desktop PCs have no battery, so Win32_Battery returns nothing.
# ---------------------------------------------------------------
$Battery = Get-CimInstance Win32_Battery

if ($Battery) {
    Report "PASS" "Battery" "$($Battery.EstimatedChargeRemaining)% charged"
} else {
    Report "INFO" "Battery" "no battery (desktop PC)"
}


# ---------------------------------------------------------------
# Check 7: Pending restart
# Windows creates this registry key when an update needs a restart to finish.
# ---------------------------------------------------------------
$RebootKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"

if (Test-Path $RebootKey) {
    Report "WARN" "Pending restart" "Windows needs a restart to finish installing updates"
} else {
    Report "PASS" "Pending restart" "no restart needed"
}


# ---------------------------------------------------------------
# Check 8: Internet
# Invoke-WebRequest tries to load a small web page. If it works,
# the internet and DNS are working. try/catch handles the error if it fails.
# ---------------------------------------------------------------
try {
    Invoke-WebRequest -Uri "http://example.com" -UseBasicParsing -TimeoutSec 10 | Out-Null
    Report "PASS" "Internet" "example.com is reachable"
} catch {
    Report "FAIL" "Internet" "example.com could not be reached, check Wi-Fi or the network"
}


# ---------------------------------------------------------------
# Check 9: Top 5 apps by CPU time (information only)
# Get-Process lists the running apps; we sort by CPU time and keep five.
# ---------------------------------------------------------------
Write-Host ""
Add-Content -Path $ReportFile -Value ""
Write-Host "Top 5 apps by CPU time:"
Add-Content -Path $ReportFile -Value "Top 5 apps by CPU time:"

$TopApps = Get-Process | Sort-Object CPU -Descending | Select-Object -First 5
foreach ($App in $TopApps) {
    $Line = "  $($App.ProcessName) ($([math]::Round($App.CPU, 1)) seconds)"
    Write-Host $Line
    Add-Content -Path $ReportFile -Value $Line
}


# ---------------------------------------------------------------
# Summary
# ---------------------------------------------------------------
$Summary = "Summary: $PassCount passed, $WarnCount warnings, $FailCount failed"
Write-Host ""
Write-Host $Summary
Add-Content -Path $ReportFile -Value ""
Add-Content -Path $ReportFile -Value $Summary
Write-Host "Report saved to: $ReportFile"
