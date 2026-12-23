# Mac health check

Run it in Terminal:

```bash
chmod +x health-check-mac.sh     # only needed the first time
./health-check-mac.sh
```

The report is saved on the Desktop as `health-report-<computer>-<date>.txt`.

Checks: macOS version (warns if older than version 15), uptime, CPU load,
memory, disk space, battery and internet, plus the top 5 apps using the CPU.

Works on any recent macOS and older versions back to the 2010s, using only
tools that come with the Mac.
