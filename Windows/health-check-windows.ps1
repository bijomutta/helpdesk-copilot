<#
==========================================================================
 1. ABOUT THIS SCRIPT
==========================================================================
 health-check-windows.ps1 - first-line device health check for Windows
 Part of helpdesk-copilot by Bijo Joseph. MIT licence.

 Runs the checks a service desk technician usually does first on a Windows
 PC and writes a self-contained HTML report that can be attached to a ticket.

 Compatibility: Windows 7 / Server 2008 R2 (PowerShell 2.0) up to Windows 11
 and PowerShell 7. Uses only what ships with Windows, so nothing needs to be
 installed. Does not need admin rights and changes nothing on the PC.

 Usage (from a PowerShell window in this folder):
   .\health-check-windows.ps1                 run all checks, report on the Desktop
   .\health-check-windows.ps1 -Open           also open the report in the browser
   .\health-check-windows.ps1 -Offline        skip network checks
   .\health-check-windows.ps1 -Updates        also ask Windows Update (slow)
   .\health-check-windows.ps1 -Output C:\Temp\report.html

 If Windows blocks the script, run it this way instead (or double-click
 health-check-windows.cmd):
   powershell -ExecutionPolicy Bypass -File .\health-check-windows.ps1

 Exit codes: 0 = no failures, 2 = at least one check failed, 1 = could not run.
#>

# ==========================================================================
# 2. OPTIONS TYPED AFTER THE SCRIPT NAME
# ==========================================================================
# PowerShell reads these switches by itself. Example: -Open sets $Open.
param(
    [string]$Output = "",
    [switch]$Offline,
    [switch]$Open,
    [switch]$Updates,
    [switch]$Version,
    [switch]$Help
)

# ==========================================================================
# 3. SETTINGS
# ==========================================================================
# ScriptVersion: the version of this script, shown in the report footer.
# MinBuildHomePro: oldest Windows 11 build still updated for Home and Pro.
#   26200 = version 25H2 (24H2 Home/Pro updates ended 13 Oct 2026).
# MinBuildEnterprise: oldest build still updated for Enterprise/Education.
#   26100 = version 24H2 (supported until 12 Oct 2027).
# Last reviewed: December 2026. Update these each autumn.
# UpdateWarnDays: warn when no update has been installed for this many days.
$ScriptVersion      = "1.0.0"
$MinBuildHomePro    = 26200
$MinBuildEnterprise = 26100
$UpdateWarnDays     = 45
$CpuSampleDelay     = 1     # seconds between the two CPU readings

if ($Version) { Write-Output "health-check-windows $ScriptVersion"; exit 0 }
if ($Help) {
    # Print the instructions from the header comment above.
    $lines = Get-Content -Path $MyInvocation.MyCommand.Path
    $lines[4..24] | ForEach-Object { $_ }
    exit 0
}

# ==========================================================================
# 4. MAKE SURE THIS IS WINDOWS
# ==========================================================================
# On any other system, stop with a clear message, because the checks below
# use Windows-only features. HC_ALLOW_NON_WINDOWS=1 is only used by the
# automated tests, which run on Linux with fake Windows data.
if ($env:OS -ne "Windows_NT" -and $env:HC_ALLOW_NON_WINDOWS -ne "1") {
    Write-Error "This script is for Windows. Use the Mac or Linux version on other systems."
    exit 1
}

# ==========================================================================
# 5. WHERE THE RESULTS ARE STORED
# ==========================================================================
# One list holds one entry per check, like the rows of a table:
#   Name = name of the check        Status = pass, warn, fail or info
#   Value = what was found          Advice = next step for the technician
$script:Checks = @()

# Add-Check: adds one row to the table. Every check calls it once at the end.
function Add-Check($Name, $Status, $Value, $Advice) {
    # Build one row (a small object with four fields) and add it to the list.
    $script:Checks += New-Object PSObject -Property @{
        Name = $Name; Status = $Status; Value = [string]$Value; Advice = [string]$Advice
    }
}

# ==========================================================================
# 6. HOW THE SCRIPT READS WINDOWS (data helpers)
# ==========================================================================
# Every reading from Windows goes through these small functions. That keeps
# the checks simple, and lets the automated tests swap in fake data.

# Test-HasCommand: checks whether a command exists in this PowerShell.
function Test-HasCommand($Name) {
    # Get-Command finds the command; [bool] turns "found / not found" into true / false.
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

# Get-HcWmi: reads a Windows management (WMI) class. Uses Get-CimInstance on
# newer PowerShell and Get-WmiObject on PowerShell 2.0 (Windows 7).
function Get-HcWmi($Class, $Namespace = "root\cimv2", $Filter = $null) {
    try {
        # Newer PowerShell (3.0 and later): use the modern CIM command.
        if (Test-HasCommand "Get-CimInstance") {
            if ($Filter) { return Get-CimInstance -ClassName $Class -Namespace $Namespace -Filter $Filter -ErrorAction Stop }
            return Get-CimInstance -ClassName $Class -Namespace $Namespace -ErrorAction Stop
        }
        # PowerShell 2.0 (Windows 7) has no CIM command, so use the older WMI command.
        if ($Filter) { return Get-WmiObject -Class $Class -Namespace $Namespace -Filter $Filter -ErrorAction Stop }
        return Get-WmiObject -Class $Class -Namespace $Namespace -ErrorAction Stop
    # If the class is missing or access is denied, return nothing instead of an error.
    } catch { return $null }
}

# Get-HcRegValue: reads one value from the registry, or $null if missing.
function Get-HcRegValue($Path, $Name) {
    # Read the value; if the key or value does not exist, return nothing.
    try { return (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name } catch { return $null }
}

# Test-HcRegKey: true if a registry key exists.
function Test-HcRegKey($Path) { return (Test-Path -Path $Path) }

# Test-HcPing: one ping with a short timeout; true if it answered.
function Test-HcPing($Address) {
    try {
        # Send one ping and wait up to 1500 milliseconds (1.5 seconds) for a reply.
        $reply = (New-Object System.Net.NetworkInformation.Ping).Send($Address, 1500)
        return ($reply.Status -eq "Success")
    } catch { return $false }
}

# Resolve-HcDns: turns a website name into an address, or $null.
function Resolve-HcDns($HostName) {
    try {
        # Ask DNS for every address of the name.
        $addresses = [System.Net.Dns]::GetHostAddresses($HostName)
        # Prefer a classic IPv4 address (InterNetwork); otherwise take the first one.
        foreach ($a in $addresses) { if ($a.AddressFamily -eq "InterNetwork") { return $a.ToString() } }
        if ($addresses.Count -gt 0) { return $addresses[0].ToString() }
    } catch { Write-Verbose "DNS lookup failed: $_" }
    return $null
}

# Get-HcHttp: downloads a small web page; returns its status code and text.
function Get-HcHttp($Url) {
    # Start with "no answer" (code 0, empty text); filled in if the page loads.
    $result = New-Object PSObject -Property @{ Code = 0; Body = "" }
    try {
        # Prepare the request and give up after 8 seconds.
        $request = [System.Net.WebRequest]::Create($Url)
        $request.Timeout = 8000
        # Send it, then read the page text and the status code (200 means OK).
        $response = $request.GetResponse()
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
        $result.Body = $reader.ReadToEnd()
        $result.Code = [int]$response.StatusCode
        # Close the connection.
        $reader.Close(); $response.Close()
    } catch { Write-Verbose "Web request failed: $_" }
    return $result
}

# Get-HcDiskHealth: health of each physical disk. Uses Get-PhysicalDisk on
# Windows 8 and later, and the older disk drive status on Windows 7.
function Get-HcDiskHealth {
    # Collect one health word per disk, for example "Healthy".
    $list = @()
    # Windows 8 and later: Get-PhysicalDisk reports Healthy / Warning / Unhealthy.
    if (Test-HasCommand "Get-PhysicalDisk") {
        try {
            foreach ($d in (Get-PhysicalDisk -ErrorAction Stop)) { $list += [string]$d.HealthStatus }
            if ($list.Count -gt 0) { return $list }
        } catch { Write-Verbose "Get-PhysicalDisk failed, using the older method: $_" }
    }
    # Windows 7 fallback: the drive status is "OK", "Pred Fail" (failure predicted) and so on.
    foreach ($d in @(Get-HcWmi "Win32_DiskDrive")) { if ($d) { $list += [string]$d.Status } }
    return $list
}

# Get-HcLastUpdate: date of the most recently installed Windows update.
function Get-HcLastUpdate {
    # Go through every installed update and keep the newest install date.
    $latest = $null
    try {
        foreach ($h in (Get-HotFix -ErrorAction Stop)) {
            $d = $null
            try { $d = [DateTime]$h.InstalledOn } catch { Write-Verbose "Update has no readable date: $_" }
            if ($d -and (-not $latest -or $d -gt $latest)) { $latest = $d }
        }
    } catch { Write-Verbose "Could not list installed updates: $_" }
    return $latest
}

# Get-HcPendingUpdates: number of updates Windows Update has waiting (slow).
function Get-HcPendingUpdates {
    try {
        # Ask the Windows Update service which updates are not installed yet.
        $session = New-Object -ComObject Microsoft.Update.Session
        $search = $session.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
        return [int]$search.Updates.Count
    # -1 means "could not ask" (for example no internet or the service is off).
    } catch { return -1 }
}

# ConvertTo-HcDate: WMI gives dates as text on old systems; this converts them.
function ConvertTo-HcDate($Value) {
    # Newer PowerShell already gives a date; Windows 7 gives text like
    # "20261214093000.000000-300", which the converter turns into a date.
    if ($Value -is [DateTime]) { return $Value }
    if ($Value) { try { return [System.Management.ManagementDateTimeConverter]::ToDateTime($Value) } catch { Write-Verbose "Unreadable date: $_" } }
    return $null
}

# Format-HcSize: turns bytes into a readable size, for example "72.4 GB".
function Format-HcSize($Bytes) {
    # Divide by 1024 until the number is small, moving up one unit each time.
    $units = @("B", "KB", "MB", "GB", "TB"); $i = 0; $v = [double]$Bytes
    while ($v -ge 1024 -and $i -lt 4) { $v = $v / 1024; $i++ }
    return ("{0:0.0} {1}" -f $v, $units[$i])
}

# ConvertTo-HcHtml: makes text safe to place in the HTML report.
function ConvertTo-HcHtml($Text) {
    # Replaces characters such as < > & with safe codes.
    return [System.Security.SecurityElement]::Escape([string]$Text)
}

# The automated tests replace the data helpers above with fake ones.
if ($env:HC_MOCK_FILE -and $env:HC_ALLOW_NON_WINDOWS -eq "1") { . $env:HC_MOCK_FILE }

# ==========================================================================
# 7. THE CHECKS
# ==========================================================================
# Every check follows the same pattern:
#   1. read a value from Windows
#   2. compare it with the limits
#   3. record Pass, Warning, Fail or Info with advice, using Add-Check
# If a reading is missing, the check reports "Not available" instead of
# stopping the script.
#
# How to read the last lines of each check:
#   if ($x -ge 30) { Add-Check ... "fail" ... }   = 30 or more   -> Fail
#   elseif ($x -ge 7) { Add-Check ... "warn" ... } = 7 or more    -> Warning
#   else { Add-Check ... "pass" ... }              = anything else -> Pass
# -ge means "greater than or equal", -le "less than or equal",
# -gt "greater than", -lt "less than", -match "contains this text".
# Add-Check "Name" "status" "what was found" "next step" writes the row.

# Check-Os: Windows version and edition; Warning if no longer supported.
function Check-Os {
    # Read the operating system details (name, build number, last restart).
    $os = @(Get-HcWmi "Win32_OperatingSystem")[0]
    if (-not $os) { Add-Check "Windows version" "info" "Not available"; return }
    # Caption is the full name, for example "Microsoft Windows 11 Pro".
    # BuildNumber identifies the exact version, for example 26200 = 25H2.
    $caption = ([string]$os.Caption).Trim()
    $build = [int]$os.BuildNumber
    # The registry holds the friendly version name (25H2) and the patch level (UBR).
    # Older Windows uses ReleaseId instead of DisplayVersion.
    $key = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion"
    $display = Get-HcRegValue $key "DisplayVersion"
    if (-not $display) { $display = Get-HcRegValue $key "ReleaseId" }
    $ubr = Get-HcRegValue $key "UBR"
    # Build the text shown in the report, for example
    # "Microsoft Windows 11 Pro 25H2 (build 26200.7462)".
    $buildText = [string]$build
    if ($ubr) { $buildText = "$build.$ubr" }
    $value = "$caption"
    if ($display) { $value += " $display" }
    $value += " (build $buildText)"

    # Decide the status. Server and long-term (LTSC) editions follow different
    # support dates, so they are reported for information only.
    if ($caption -match "Server") {
        Add-Check "Windows version" "info" $value "Windows Server has its own support dates; check the Microsoft lifecycle page."
    } elseif ($caption -match "LTSC|LTSB") {
        Add-Check "Windows version" "info" $value "Long-term (LTSC) editions have their own support dates; check the Microsoft lifecycle page."
    # Windows 11 (build 22000 or higher): compare with the oldest supported build.
    # Enterprise and Education editions get one extra year of support.
    } elseif ($build -ge 22000) {
        $min = $MinBuildHomePro
        if ($caption -match "Enterprise|Education") { $min = $MinBuildEnterprise }
        if ($build -ge $min) {
            Add-Check "Windows version" "pass" $value
        } else {
            Add-Check "Windows version" "warn" $value "This Windows 11 version no longer gets security updates. Install the latest feature update from Windows Update."
        }
    } else {
        Add-Check "Windows version" "warn" $value "This Windows version is out of support (no security updates without a paid extension). Upgrade to Windows 11 or plan a replacement."
    }
}

# Check-Device: maker, model, processor and memory (information only).
function Check-Device {
    # Maker, model and memory come from ComputerSystem; the processor name from Processor.
    $cs = @(Get-HcWmi "Win32_ComputerSystem")[0]
    $cpu = @(Get-HcWmi "Win32_Processor")[0]
    $parts = @()
    if ($cs) { $parts += ("{0} {1}" -f ([string]$cs.Manufacturer).Trim(), ([string]$cs.Model).Trim()) }
    if ($cpu) { $parts += ([string]$cpu.Name).Trim() }
    if ($cs -and $cs.TotalPhysicalMemory) { $parts += ((Format-HcSize $cs.TotalPhysicalMemory) + " RAM") }
    # Join the pieces with commas, or say "Not available" if nothing was read.
    if ($parts.Count -eq 0) { $parts = @("Not available") }
    Add-Check "Device" "info" ($parts -join ", ")
}

# Check-Uptime: days since the last restart; 7+ days Warning, 30+ days Fail.
function Check-Uptime {
    $os = @(Get-HcWmi "Win32_OperatingSystem")[0]
    $boot = $null
    # LastBootUpTime is when Windows last started.
    if ($os) { $boot = ConvertTo-HcDate $os.LastBootUpTime }
    if (-not $boot) { Add-Check "Uptime" "info" "Not available"; return }
    # Days since then, rounded to one decimal place.
    $days = [Math]::Round(((Get-Date) - $boot).TotalDays, 1)
    $value = "$days days"
    if ($days -ge 30) { Add-Check "Uptime" "fail" $value "Restart the PC so pending updates and patches apply." }
    elseif ($days -ge 7) { Add-Check "Uptime" "warn" $value "Suggest a restart at the end of the day." }
    else { Add-Check "Uptime" "pass" $value }
}

# Check-Cpu: how busy the processor is, averaged over two readings.
function Check-Cpu {
    # Take two readings a second apart, because one reading can catch a short spike.
    # Windows reports how busy each processor is as a percentage (LoadPercentage).
    $readings = @()
    for ($i = 0; $i -lt 2; $i++) {
        foreach ($p in @(Get-HcWmi "Win32_Processor")) {
            if ($p -and $null -ne $p.LoadPercentage) { $readings += [double]$p.LoadPercentage }
        }
        if ($i -eq 0 -and $CpuSampleDelay -gt 0) { Start-Sleep -Seconds $CpuSampleDelay }
    }
    if ($readings.Count -eq 0) { Add-Check "CPU load" "info" "Not available"; return }
    # Average the readings into one whole number.
    $avg = [Math]::Round(($readings | Measure-Object -Average).Average, 0)
    $cs = @(Get-HcWmi "Win32_ComputerSystem")[0]
    $cores = ""
    if ($cs -and $cs.NumberOfLogicalProcessors) { $cores = " on $($cs.NumberOfLogicalProcessors) logical processors" }
    $value = "$avg% busy$cores"
    if ($avg -ge 90) { Add-Check "CPU load" "fail" $value "Something is using the CPU heavily. See Top processes below or Task Manager." }
    elseif ($avg -ge 75) { Add-Check "CPU load" "warn" $value "CPU is busy; check Top processes below." }
    else { Add-Check "CPU load" "pass" $value }
}

# Check-Memory: free memory as a percentage of the total.
function Check-Memory {
    $os = @(Get-HcWmi "Win32_OperatingSystem")[0]
    if (-not $os -or -not $os.TotalVisibleMemorySize) { Add-Check "Memory" "info" "Not available"; return }
    # Windows reports total and free memory in kilobytes.
    $totalKb = [double]$os.TotalVisibleMemorySize
    $freeKb = [double]$os.FreePhysicalMemory
    # Free memory as a percentage of the total.
    $pct = [int][Math]::Floor($freeKb * 100 / $totalKb)
    $value = "$pct% free of $(Format-HcSize ($totalKb * 1024))"
    if ($pct -le 10) { Add-Check "Memory" "fail" $value "Memory is very low. Close heavy apps and browser tabs, then restart if it stays slow." }
    elseif ($pct -le 20) { Add-Check "Memory" "warn" $value "Memory is getting low; check which apps use the most in Task Manager." }
    else { Add-Check "Memory" "pass" $value }
}

# Check-Disk: free space on the Windows drive, by percentage and gigabytes.
function Check-Disk {
    # The drive Windows is installed on, usually C:.
    $drive = $env:SystemDrive
    if (-not $drive) { $drive = "C:" }
    # Read that drive's size and free space (in bytes).
    $d = @(Get-HcWmi "Win32_LogicalDisk" "root\cimv2" "DeviceID='$drive'")[0]
    if (-not $d -or -not $d.Size) { Add-Check "Disk space" "info" "Not available"; return }
    $free = [double]$d.FreeSpace; $size = [double]$d.Size
    # Judge by both the percentage and the gigabytes left, because 10% of a
    # small drive and 10% of a large drive are very different amounts.
    $pct = [int][Math]::Floor($free * 100 / $size)
    $gb = $free / 1GB
    $value = "$drive $(Format-HcSize $free) free of $(Format-HcSize $size) ($pct%)"
    if ($pct -le 5 -or $gb -lt 5) { Add-Check "Disk space" "fail" $value "Very low space: Windows updates and apps may fail. Run Disk Cleanup and clear Downloads." }
    elseif ($pct -le 15 -or $gb -lt 20) { Add-Check "Disk space" "warn" $value "Disk is filling up; plan a clean-up." }
    else { Add-Check "Disk space" "pass" $value }
}

# Check-DiskHealth: whether the drives report themselves healthy.
function Check-DiskHealth {
    # One health word per physical disk.
    $states = @(Get-HcDiskHealth)
    if ($states.Count -eq 0) { Add-Check "Disk health" "info" "Not reported"; return }
    $value = ($states -join ", ")
    # Any failing disk makes the check fail; any warning makes it a warning.
    if ($value -match "Unhealthy|Pred Fail|Error") {
        Add-Check "Disk health" "fail" $value "A drive reports a problem. Back up now and arrange a repair."
    } elseif ($value -match "Warning|Degraded") {
        Add-Check "Disk health" "warn" $value "A drive reports a warning; back up and check it soon."
    } else {
        Add-Check "Disk health" "pass" $value
    }
}

# Check-Battery: charge and wear; Info on desktop PCs with no battery.
function Check-Battery {
    # Desktop PCs have no battery, so the check stops here for them.
    $b = @(Get-HcWmi "Win32_Battery")[0]
    if (-not $b) { Add-Check "Battery" "info" "No battery (desktop PC)"; return }
    # Windows reports the battery state as a number; this turns it into words.
    $states = @{ 1 = "discharging"; 2 = "on AC power"; 3 = "fully charged"; 6 = "charging"; 7 = "charging"; 8 = "charging"; 9 = "charging" }
    $state = $states[[int]$b.BatteryStatus]
    $value = "$($b.EstimatedChargeRemaining)%"
    if ($state) { $value += " ($state)" }
    # Wear: compare the charge the battery holds today with what it held when new.
    # Some laptops only share this with admin rights; then wear is skipped.
    $design = @(Get-HcWmi "BatteryStaticData" "root\wmi")[0]
    $full = @(Get-HcWmi "BatteryFullChargedCapacity" "root\wmi")[0]
    if ($design -and $full -and $design.DesignedCapacity -gt 0) {
        $health = [int][Math]::Round([double]$full.FullChargedCapacity * 100 / [double]$design.DesignedCapacity)
        $value += ", holds $health% of its original charge"
        if ($health -le 50) { Add-Check "Battery" "fail" $value "Battery is worn out; arrange a replacement."; return }
        if ($health -le 80) { Add-Check "Battery" "warn" $value "Battery is wearing out; plan a replacement."; return }
    }
    Add-Check "Battery" "pass" $value
}

# Check-PendingRestart: whether Windows is waiting for a restart to finish updates.
function Check-PendingRestart {
    # Windows creates these registry keys when an update needs a restart to finish.
    $wu = Test-HcRegKey "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"
    $cbs = Test-HcRegKey "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending"
    if ($wu -or $cbs) {
        Add-Check "Pending restart" "warn" "Windows is waiting for a restart to finish installing updates" "Restart the PC."
    } else {
        Add-Check "Pending restart" "pass" "No restart pending"
    }
}

# Check-LastUpdate: days since the last Windows update was installed.
function Check-LastUpdate {
    # Date of the newest installed update.
    $last = Get-HcLastUpdate
    if (-not $last) { Add-Check "Last update installed" "info" "Not available"; return }
    # Days since then, compared with the UpdateWarnDays setting.
    $days = [int][Math]::Floor(((Get-Date) - $last).TotalDays)
    $value = "$($last.ToString('yyyy-MM-dd')) ($days days ago)"
    if ($days -ge $UpdateWarnDays) {
        Add-Check "Last update installed" "warn" $value "No updates for over $UpdateWarnDays days. Open Windows Update and install what is waiting."
    } else {
        Add-Check "Last update installed" "pass" $value
    }
}

# Check-Network: whether there is a gateway (router) and it answers ping.
# The final status is decided after the internet check, because many routers
# and VPNs ignore ping even when everything works.
function Check-Network {
    # Find the first connected network adapter that has a gateway (router).
    $cfg = $null
    foreach ($a in @(Get-HcWmi "Win32_NetworkAdapterConfiguration" "root\cimv2" "IPEnabled=TRUE")) {
        if ($a -and $a.DefaultIPGateway) { $cfg = $a; break }
    }
    # No gateway means not connected. Otherwise ping the router and hand the
    # results back; the Network row is written in section 8.
    if (-not $cfg) { return New-Object PSObject -Property @{ Gateway = $null; Adapter = $null; Answers = $false } }
    $gw = @($cfg.DefaultIPGateway)[0]
    return New-Object PSObject -Property @{ Gateway = $gw; Adapter = [string]$cfg.Description; Answers = (Test-HcPing $gw) }
}

# Check-Dns: whether website names resolve to addresses, and how fast.
function Check-Dns {
    # Time how long it takes to look up example.com.
    $name = "example.com"
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $ip = Resolve-HcDns $name
    $watch.Stop()
    $ms = [int]$watch.ElapsedMilliseconds
    # No address = DNS is not working; more than half a second = slow.
    if (-not $ip) { Add-Check "DNS lookup" "fail" "$name could not be resolved" "Check DNS settings, VPN or proxy; try another network."; return }
    if ($ms -gt 500) { Add-Check "DNS lookup" "warn" "$name -> $ip in $ms ms" "DNS is slow; check the DNS server or VPN." }
    else { Add-Check "DNS lookup" "pass" "$name -> $ip in $ms ms" }
}

# Check-Internet: whether the Microsoft connection test page can be reached.
# Plain HTTP on purpose: older Windows versions cannot use modern HTTPS settings.
function Check-Internet {
    # Time the download of the Microsoft test page.
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $r = Get-HcHttp "http://www.msftconnecttest.com/connecttest.txt"
    $watch.Stop()
    $ms = [int]$watch.ElapsedMilliseconds
    # Code 200 means the page loaded. Anything else means no internet.
    if ($r.Code -ne 200) {
        Add-Check "Internet" "fail" "No response from the Microsoft test page" "Check the connection, proxy or captive portal (hotel / guest Wi-Fi login page)."
        return $false
    }
    # The page should say "Microsoft Connect Test". Anything else means a hotel
    # or guest Wi-Fi login page, or a proxy, answered instead.
    if ($r.Body -notmatch "Microsoft Connect Test") {
        Add-Check "Internet" "warn" "A different page came back (login page or proxy)" "Open a browser and complete the Wi-Fi or proxy sign-in."
        return $false
    }
    if ($ms -ge 1500) { Add-Check "Internet" "warn" "Reached the Microsoft test page in $ms ms" "Connection is slow." }
    else { Add-Check "Internet" "pass" "Reached the Microsoft test page in $ms ms" }
    return $true
}

# Check-Updates: updates waiting in Windows Update (only with -Updates).
function Check-Updates {
    # -1 = could not ask, 0 = up to date, more than 0 = updates waiting.
    $n = Get-HcPendingUpdates
    if ($n -lt 0) { Add-Check "Software updates" "info" "Could not ask Windows Update" }
    elseif ($n -eq 0) { Add-Check "Software updates" "pass" "Windows is up to date" }
    else { Add-Check "Software updates" "warn" "$n update(s) available" "Install updates from Windows Update and restart." }
}

# Check-TopProcesses: the five apps using the most CPU (information only).
function Check-TopProcesses {
    $cs = @(Get-HcWmi "Win32_ComputerSystem")[0]
    # Windows counts each process's CPU use across all processors added together,
    # so divide by the number of processors to get a percentage of the whole PC.
    $cores = 1
    if ($cs -and $cs.NumberOfLogicalProcessors) { $cores = [int]$cs.NumberOfLogicalProcessors }
    # Read every process, drop the "_Total" and "Idle" lines, sort by CPU use
    # and keep the top five.
    $procs = @(Get-HcWmi "Win32_PerfFormattedData_PerfProc_Process") |
        Where-Object { $_ -and $_.Name -ne "_Total" -and $_.Name -ne "Idle" } |
        Sort-Object { [double]$_.PercentProcessorTime } -Descending |
        Select-Object -First 5
    $parts = @()
    foreach ($p in $procs) {
        # Windows numbers repeated names (msedge#3); "#3" is removed for readability.
        $parts += ("{0} {1:0.0}%" -f ($p.Name -replace "#\d+$", ""), ([double]$p.PercentProcessorTime / $cores))
    }
    if ($parts.Count -eq 0) { $parts = @("Not available") }
    Add-Check "Top processes (CPU)" "info" ($parts -join "; ")
}

# ==========================================================================
# 8. RUN THE CHECKS
# ==========================================================================
# Network checks are skipped with -Offline; the Windows Update check runs
# only with -Updates.
Check-Os
Check-Device
Check-Uptime
Check-Cpu
Check-Memory
Check-Disk
Check-DiskHealth
Check-Battery
Check-PendingRestart
Check-LastUpdate
if (-not $Offline) {
    # Read the network first; its row is written after the internet check below.
    $net = Check-Network
    $netIndex = $script:Checks.Count
    Check-Dns
    $online = Check-Internet
    # Decide the network row now that we know whether the internet works.
    if (-not $net.Gateway) {
        Add-Check "Network" "fail" "No default gateway (not connected)" "Check Wi-Fi or the cable, then turn Wi-Fi off and on."
    } elseif ($net.Answers) {
        Add-Check "Network" "pass" "Connected, router $($net.Gateway) responds"
    } elseif ($online) {
        Add-Check "Network" "pass" "Connected, router $($net.Gateway) ignores ping (normal for many routers and VPNs); internet works"
    } else {
        Add-Check "Network" "warn" "Connected, router $($net.Gateway) did not answer" "Restart the router or reconnect to the network."
    }
    # Move the Network row up so it appears before the DNS and Internet rows.
    $last = $script:Checks.Count - 1
    $script:Checks = @($script:Checks[0..($netIndex - 1)]) + @($script:Checks[$last]) + @($script:Checks[$netIndex..($last - 1)])
}
if ($Updates) { Check-Updates }
Check-TopProcesses

# ==========================================================================
# 9. PREPARE THE SUMMARY
# ==========================================================================
# The computer's name and the time, shown in the report title and file name.
$HostName = $env:COMPUTERNAME
if (-not $HostName) { $HostName = [System.Net.Dns]::GetHostName() }
$Stamp = Get-Date -Format "yyyy-MM-dd HH:mm"
# Default report location: the Desktop (this also finds a OneDrive Desktop),
# or the current folder if there is no Desktop.
if (-not $Output) {
    $desktop = [Environment]::GetFolderPath("Desktop")
    if (-not $desktop -or -not (Test-Path $desktop)) { $desktop = (Get-Location).Path }
    $Output = Join-Path $desktop ("health-report-{0}-{1}.html" -f $HostName, (Get-Date -Format "yyyyMMdd-HHmm"))
}

# Count passes, warnings and failures, then set the overall status:
# any Fail = Fail; otherwise any Warning = Warning; otherwise Pass.
$NPass = @($script:Checks | Where-Object { $_.Status -eq "pass" }).Count
$NWarn = @($script:Checks | Where-Object { $_.Status -eq "warn" }).Count
$NFail = @($script:Checks | Where-Object { $_.Status -eq "fail" }).Count
if ($NFail -gt 0) { $Overall = "fail" } elseif ($NWarn -gt 0) { $Overall = "warn" } else { $Overall = "pass" }

# Colours and words shown for each status.
$Colors = @{ pass = "#1f7a4d"; warn = "#b26a00"; fail = "#b42318"; info = "#475467" }
$Labels = @{ pass = "Pass"; warn = "Warning"; fail = "Fail"; info = "Info" }

# ==========================================================================
# 10. WRITE THE HTML REPORT
# ==========================================================================
# Part 1 is the top of the page (styles, title, summary cards). The loop adds
# one table row per check. Part 2 closes the page. The result is saved to
# the report file.
# Build one HTML table row per check: name, coloured status, result, next step.
$rows = ""
foreach ($c in $script:Checks) {
    $rows += "<tr><td>$(ConvertTo-HcHtml $c.Name)</td><td><span class=`"tag`" style=`"background:$($Colors[$c.Status])`">$($Labels[$c.Status])</span></td><td>$(ConvertTo-HcHtml $c.Value)</td><td>$(ConvertTo-HcHtml $c.Advice)</td></tr>`n"
}
# The whole page as one block of text. $( ... ) inserts a value into it.
$html = @"
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Health check - $(ConvertTo-HcHtml $HostName)</title>
<style>
body{font:15px/1.5 "Segoe UI",Helvetica,Arial,sans-serif;margin:0;background:#f6f7f9;color:#101828}
main{max-width:980px;margin:0 auto;padding:28px 20px}
h1{font-size:26px;margin:0 0 4px}.meta{color:#475467;margin:0 0 18px}
.cards{margin-bottom:18px}.card{display:inline-block;background:#fff;border:1px solid #e4e7ec;border-radius:10px;padding:12px 16px;min-width:110px;margin:0 8px 8px 0}
.card b{display:block;font-size:24px}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #e4e7ec}
th,td{text-align:left;padding:10px 12px;border-bottom:1px solid #eef0f3;vertical-align:top}
th{background:#f2f4f7;font-size:13px;color:#344054}
.tag{color:#fff;border-radius:99px;padding:2px 10px;font-size:12px;font-weight:bold;white-space:nowrap}
footer{color:#667085;font-size:13px;margin-top:14px}
</style></head><body><main>
<h1>Windows health check: $(ConvertTo-HcHtml $HostName)</h1>
<p class="meta">Generated $Stamp &middot; overall:
<span class="tag" style="background:$($Colors[$Overall])">$($Labels[$Overall])</span></p>
<div class="cards">
<div class="card"><b style="color:$($Colors['pass'])">$NPass</b>passed</div>
<div class="card"><b style="color:$($Colors['warn'])">$NWarn</b>warnings</div>
<div class="card"><b style="color:$($Colors['fail'])">$NFail</b>failed</div>
</div>
<table><thead><tr><th>Check</th><th>Status</th><th>Result</th><th>Next step</th></tr></thead><tbody>
$rows</tbody></table>
<footer>health-check-windows $ScriptVersion, part of helpdesk-copilot. Read-only checks; no data leaves this PC.</footer>
</main></body></html>
"@
try {
    # Save the page as UTF-8 text.
    [System.IO.File]::WriteAllText($Output, $html, (New-Object System.Text.UTF8Encoding($false)))
} catch {
    Write-Error "Could not write the report to $Output"
    exit 1
}

# ==========================================================================
# 11. TERMINAL SUMMARY AND FINISH
# ==========================================================================
# Print a short version in the window, one coloured line per check.
Write-Host "Windows health check: $HostName ($NPass passed, $NWarn warnings, $NFail failed)"
# Short labels and colours for each status in the window.
$marks = @{ pass = "OK  "; warn = "WARN"; fail = "FAIL"; info = "INFO" }
$fg = @{ pass = "Green"; warn = "Yellow"; fail = "Red"; info = "Gray" }
foreach ($c in $script:Checks) {
    Write-Host ("  [{0}] {1}: {2}" -f $marks[$c.Status], $c.Name, $c.Value) -ForegroundColor $fg[$c.Status]
}
Write-Host "Report saved: $Output"

# Open the report in the browser if -Open was used.
# Exit code 2 means at least one check failed; 0 means none failed.
if ($Open) { Invoke-Item $Output }
if ($NFail -gt 0) { exit 2 }
exit 0
