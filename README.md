# helpdesk-copilot

![Run health checks](https://github.com/bijomutta/helpdesk-copilot/actions/workflows/ci.yml/badge.svg)

Simple health check scripts for IT service desk work. Each script checks the
basics a technician looks at first on a ticket and saves the results in a
text file that can be attached to the ticket.

| Computer | Script | Language |
|---|---|---|
| Mac | [`Mac/health-check-mac.sh`](Mac/) | Bash |
| Windows | [`Windows/health-check-windows.ps1`](Windows/) | PowerShell |
| Linux | [`Linux/health-check-linux.sh`](Linux/) | Bash |

## What every script checks

- Operating system version
- Uptime (days since the last restart)
- CPU load
- Free memory
- Free disk space
- Battery (laptops)
- Internet connection
- The top 5 apps using the CPU

The Windows script also checks whether Windows is waiting for a restart to
finish installing updates.

Each check prints **PASS**, **WARN** or **FAIL**. The scripts only read
information: they change nothing and do not need admin rights.

## Example output

```
Linux health check for my-laptop
-------------------------------------
[INFO] Linux version: Ubuntu 24.04.5 LTS, kernel 6.8.0
[PASS] Uptime: 2 days
[PASS] CPU load: load 0.42 on 8 cores
[PASS] Memory: 61% free
[PASS] Disk space: 48% used, 120G free
[PASS] Battery: 87% charged
[PASS] Internet: example.com is reachable

Summary: 6 passed, 0 warnings, 0 failed
Report saved to: /home/me/health-report-my-laptop-2026-12-23.txt
```

## Automated testing

Every time code is pushed, GitHub Actions runs each script on a real Mac,
Windows and Linux computer from GitHub. Each report is shown on the run's
Summary page and can also be downloaded.
See the [Actions tab](https://github.com/bijomutta/helpdesk-copilot/actions).

## Next steps

1. Combine the three scripts into one program.
2. Add simple security checks, such as accounts with admin rights, screen
   lock, disk encryption and firewall status.

## Licence

MIT. Copyright (c) 2026 Bijo Joseph.
