# health-check-windows

A first-line health check for Windows, written for service desk work. It runs
the checks a technician usually does at the start of a ticket and saves a
self-contained HTML report that can be attached to the ticket.

## Compatibility

- Windows 7 / Server 2008 R2 (PowerShell 2.0) up to Windows 11 and PowerShell 7.
- Uses only what ships with Windows. Nothing has to be installed.
- Runs as a normal user. No admin rights, and nothing on the PC is changed.
  A few readings (battery wear on some laptops) need admin and are skipped
  without it.

## Run it

Easiest: double-click **health-check-windows.cmd**. The report opens in the
browser and is saved on the Desktop.

From PowerShell:

```powershell
.\health-check-windows.ps1            # report is saved on the Desktop
.\health-check-windows.ps1 -Open      # also opens the report
.\health-check-windows.ps1 -Offline   # skip network checks
.\health-check-windows.ps1 -Updates   # also ask Windows Update (slower)
.\health-check-windows.ps1 -Output C:\Temp\report.html
```

If Windows says running scripts is disabled, use:

```powershell
powershell -ExecutionPolicy Bypass -File .\health-check-windows.ps1
```

This allows the script for this one run only and changes no settings.

Exit code: `0` = no failures, `2` = at least one check failed, `1` = could not run.

## What it checks

| Check | Pass | Warning | Fail |
|---|---|---|---|
| Windows version | still supported by Microsoft | no longer gets security updates | |
| Uptime | under 7 days | 7 to 30 days | 30 days or more |
| CPU load | under 75% | 75 to 89% | 90% or more |
| Memory free | over 20% | 11 to 20% | 10% or less |
| Disk space free (Windows drive) | over 15% and 20 GB | 15% or less, or under 20 GB | 5% or less, or under 5 GB |
| Disk health | Healthy / OK | Warning / Degraded | Unhealthy / Pred Fail |
| Battery | holds over 80% of original charge | 51 to 80% | 50% or less |
| Pending restart | none | restart needed to finish updates | |
| Last update installed | within 45 days | 45 days or more | |
| Network | router answers, or internet works | router silent and internet down | no default gateway |
| DNS lookup | under 500 ms | slow | cannot resolve |
| Internet | Microsoft test page under 1.5 s | slow, or a login/proxy page came back | no response |
| Software updates (`-Updates`) | up to date | updates waiting | |

Device details and the top CPU processes are listed for information.

Supported Windows versions change every year. Update `MinBuildHomePro` and
`MinBuildEnterprise` at the top of the script each autumn.

## Privacy

All checks are read-only. The only network traffic is one DNS lookup for
example.com, one ping to the local router and one request to Microsoft's
connection test page. No data leaves the PC.

## Tests

`tests/test-windows.ps1` (in the repository root) runs the script against fake
Windows data in `tests/mocks-windows.ps1`, so the logic can be tested on any
machine with PowerShell. CI also runs the real script on a GitHub Windows
runner with both Windows PowerShell 5.1 and PowerShell 7.
