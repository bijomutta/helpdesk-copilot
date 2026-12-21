# Fake Windows data for tests/test-windows.ps1.
# health-check-windows.ps1 loads this file (only when HC_ALLOW_NON_WINDOWS=1
# and HC_MOCK_FILE point to it) so its checks can run on any machine.
# Each M_* environment variable changes one reading to create a scenario.

# Skip the one-second pause between CPU readings to keep the tests fast.
$script:CpuSampleDelay = 0

function Get-HcEnv($Name, $Default) {
    $v = [Environment]::GetEnvironmentVariable($Name)
    if ($null -eq $v -or $v -eq "") { return $Default }
    return $v
}

function Get-HcWmi($Class, $Namespace = "root\cimv2", $Filter = $null) {
    switch ($Class) {
        "Win32_OperatingSystem" {
            return New-Object PSObject -Property @{
                Caption = (Get-HcEnv "M_CAPTION" "Microsoft Windows 11 Pro")
                BuildNumber = (Get-HcEnv "M_BUILD" "26200")
                LastBootUpTime = (Get-Date).AddDays(-[double](Get-HcEnv "M_UPDAYS" "2"))
                TotalVisibleMemorySize = 16777216
                FreePhysicalMemory = [double](Get-HcEnv "M_MEMFREE" "40") * 167772.16
            }
        }
        "Win32_ComputerSystem" {
            return New-Object PSObject -Property @{
                Manufacturer = "Dell Inc."; Model = "Latitude 5440"
                TotalPhysicalMemory = 17179869184; NumberOfLogicalProcessors = 8
            }
        }
        "Win32_Processor" {
            return New-Object PSObject -Property @{
                Name = "13th Gen Intel(R) Core(TM) i5-1345U"; LoadPercentage = [int](Get-HcEnv "M_CPU" "12")
            }
        }
        "Win32_LogicalDisk" {
            return New-Object PSObject -Property @{
                DeviceID = "C:"; Size = 255999324160; FreeSpace = [double](Get-HcEnv "M_DISKFREE_GB" "80") * 1GB
            }
        }
        "Win32_DiskDrive" { return New-Object PSObject -Property @{ Status = "OK" } }
        "Win32_Battery" {
            if ((Get-HcEnv "M_DESKTOP" "") -eq "1") { return $null }
            return New-Object PSObject -Property @{ EstimatedChargeRemaining = 76; BatteryStatus = 1 }
        }
        "BatteryStaticData" {
            if ((Get-HcEnv "M_DESKTOP" "") -eq "1") { return $null }
            return New-Object PSObject -Property @{ DesignedCapacity = 54000 }
        }
        "BatteryFullChargedCapacity" {
            if ((Get-HcEnv "M_DESKTOP" "") -eq "1") { return $null }
            return New-Object PSObject -Property @{ FullChargedCapacity = 540 * [double](Get-HcEnv "M_BATT_HEALTH" "92") }
        }
        "Win32_NetworkAdapterConfiguration" {
            if ((Get-HcEnv "M_NOGW" "") -eq "1") { return $null }
            return New-Object PSObject -Property @{ Description = "Intel(R) Wi-Fi 6E AX211"; DefaultIPGateway = @("192.168.1.1") }
        }
        "Win32_PerfFormattedData_PerfProc_Process" {
            return @(
                (New-Object PSObject -Property @{ Name = "_Total"; PercentProcessorTime = 800 }),
                (New-Object PSObject -Property @{ Name = "Idle"; PercentProcessorTime = 700 }),
                (New-Object PSObject -Property @{ Name = "msedge#3"; PercentProcessorTime = 48 }),
                (New-Object PSObject -Property @{ Name = "Teams"; PercentProcessorTime = 24 }),
                (New-Object PSObject -Property @{ Name = "explorer"; PercentProcessorTime = 8 })
            )
        }
    }
    return $null
}

function Get-HcRegValue($Path, $Name) {
    switch ($Name) {
        "DisplayVersion" { $d = Get-HcEnv "M_DISPLAY" "25H2"; if ($d -eq "none") { return $null }; return $d }
        "UBR" { return 7462 }
    }
    return $null
}

function Test-HcRegKey($Path) { return ((Get-HcEnv "M_REBOOT" "") -eq "1" -and $Path -match "RebootRequired") }
function Test-HcPing($Address) { return ((Get-HcEnv "M_PING" "1") -eq "1") }
function Resolve-HcDns($HostName) { if ((Get-HcEnv "M_NODNS" "") -eq "1") { return $null }; return "104.20.23.154" }
function Get-HcHttp($Url) {
    $code = [int](Get-HcEnv "M_HTTP" "200")
    $body = Get-HcEnv "M_HTTP_BODY" "Microsoft Connect Test"
    return New-Object PSObject -Property @{ Code = $code; Body = $body }
}
function Get-HcDiskHealth { return @(Get-HcEnv "M_DISKHEALTH" "Healthy") }
function Get-HcLastUpdate { return (Get-Date).AddDays(-[double](Get-HcEnv "M_UPDATE_DAYS" "6")) }
function Get-HcPendingUpdates { return [int](Get-HcEnv "M_PENDING" "2") }
