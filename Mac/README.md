# health-check-mac

A first-line health check for macOS, written for service desk work. It runs the
checks a technician usually does at the start of a ticket and saves a
self-contained HTML report that can be attached to the ticket.

## Compatibility

- macOS 10.7 Lion (2011) up to current releases, on Intel and Apple silicon.
- Uses only tools that ship with macOS and Bash 3.2 syntax, so nothing has to
  be installed. Python is not needed.
- Runs as a normal user. No admin password, and nothing on the Mac is changed.

## Run it

```bash
chmod +x health-check-mac.sh
./health-check-mac.sh            # report is saved on the Desktop
./health-check-mac.sh --open     # also opens the report in the browser
./health-check-mac.sh --offline  # skip network checks
./health-check-mac.sh --updates  # also check Software Update (slower)
./health-check-mac.sh -o ~/Documents/report.html
```

Exit code: `0` = no failures, `2` = at least one check failed, `1` = could not run.

## What it checks

| Check | Pass | Warning | Fail |
|---|---|---|---|
| macOS version | still supported by Apple | no longer gets regular security updates | |
| Uptime | under 7 days | 7 to 30 days | 30 days or more |
| CPU load | under 0.8 per core | 0.8 to 1.5 per core | 1.5 per core or more |
| Memory free | over 20% | 11 to 20% | 10% or less |
| Disk space free | over 15% and 20 GB | 15% or less, or under 20 GB | 5% or less, or under 5 GB |
| Disk health (SMART) | Verified | | Failing |
| Battery | condition Normal | wearing | Service / Replace |
| Network | router answers | router does not answer ping | no default route |
| DNS lookup | under 500 ms | slow | cannot resolve |
| Internet | Apple test page under 1.5 s | slow | no response |
| Software updates (`--updates`) | up to date | updates waiting | |

Device model and the top CPU processes are listed for information.

The list of supported macOS versions changes every year. Update
`MIN_SUPPORTED_MAJOR` at the top of the script each autumn when Apple releases
a new version.

## Privacy

All checks are read-only. The only network traffic is one DNS lookup for
example.com, one ping to the local router and one request to Apple's
captive-portal test page. No data leaves the Mac.

## Tests

`tests/test-mac.sh` (in the repository root) runs the script against fake macOS commands in
`tests/stubs-mac`, so the logic can be tested on any machine. CI also runs the
real script on a GitHub macOS runner with Apple's `/bin/bash` 3.2.
