# Windows health check

Easiest way: double-click **health-check-windows.cmd**.

Or in PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\health-check-windows.ps1
```

`-ExecutionPolicy Bypass` lets the script run this one time without changing
any Windows settings.

The report is saved on the Desktop as `health-report-<computer>-<date>.txt`.

Checks: Windows version (warns if older than Windows 11), uptime, CPU load,
memory, disk space, battery, pending restart and internet, plus the top 5
apps by CPU time.

Works on Windows 8 and later (PowerShell 3 or newer, including PowerShell 7).
