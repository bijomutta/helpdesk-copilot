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

## Test results

Every push runs automatic checks (GitHub Actions) on real Mac and Windows
machines and on Linux. Latest results, from CI run #2 (commit `1a385c2`):

| Job | Result |
|---|---|
| Mac script: ShellCheck + 27 automated tests (Linux) | Passed |
| Mac script on a real macOS runner (Apple Bash 3.2) | Passed |
| Windows script: PSScriptAnalyzer + 41 automated tests (Linux) | Passed |
| Windows script on a real Windows runner (PowerShell 5.1 and 7) | Passed |

![CI run summary](docs/ci-results/ci-run-summary.png)

<details>
<summary>Output from the real Windows and Mac runs, and the test summary</summary>

![Windows run](docs/ci-results/windows-ci-run.png)

![Mac run](docs/ci-results/mac-ci-run.png)

The Mac runner reported a very high CPU load (119 on 3 cores) right after
starting up, so the check correctly marked it as Fail. The runner's long
machine name is shortened in this image.

![Tests](docs/ci-results/tests-ci-results.png)

</details>

## Roadmap

1. Health checks for macOS, Windows and Linux (macOS and Windows done).
2. One combined entry point that picks the right check for the system.
3. Security audits: weak or non-expiring passwords, accounts with admin rights,
   guest and inactive accounts, screen lock, disk encryption, firewall and
   other common identity, access and privilege risks.

## Repository layout

```
docs/       test result images from CI
Mac/        macOS health check, its README and a sample result
Windows/    Windows health check, its README and a double-click launcher
Linux/      Linux health check (planned)
tests/      automated tests using fake system commands
.github/    automatic checks that run on every upload (GitHub Actions)
```

## Licence

MIT. Copyright (c) 2026 Bijo Joseph.
