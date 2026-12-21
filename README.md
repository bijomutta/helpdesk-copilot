# helpdesk-copilot

![CI](https://github.com/OWNER/helpdesk-copilot/actions/workflows/ci.yml/badge.svg)

Practical tools for IT service desk work, built to run on the machines support
teams actually meet, including older ones.

## Current release: device health check

| Platform | Program | Status |
|---|---|---|
| macOS 10.7 (2011) and later | [`Mac/health-check-mac.sh`](Mac/) | Available |
| Windows 7 and later | [`Windows/health-check-windows.ps1`](Windows/) (PowerShell 2.0 to 7) | Available |
| Linux | [`Linux/`](Linux/) (POSIX shell) | Planned |

Each platform has its own program so it can use only the tools already built
into that system. No installs, no admin rights, read-only.

### Sample result (macOS 26 Tahoe, Apple M4)

![Mac health check result](Mac/health-check-mac-results.png)

Device name, network details and running apps are redacted.

## Roadmap

1. Health checks for macOS, Windows and Linux (macOS and Windows done).
2. One combined entry point that picks the right check for the system.
3. Security audits: weak or non-expiring passwords, accounts with admin rights,
   guest and inactive accounts, screen lock, disk encryption, firewall and
   other common identity, access and privilege risks.

## Repository layout

```
Mac/        macOS health check, its README and a sample result
Windows/    Windows health check, its README and a double-click launcher
Linux/      Linux health check (planned)
tests/      automated tests using fake system commands
.github/    automatic checks that run on every upload (GitHub Actions)
```

## Licence

MIT. Copyright (c) 2026 Bijo Joseph.
