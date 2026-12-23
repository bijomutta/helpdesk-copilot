# Linux health check

Run it in a terminal:

```bash
chmod +x health-check-linux.sh     # only needed the first time
./health-check-linux.sh
```

The report is saved in the home folder as `health-report-<computer>-<date>.txt`.

Checks: Linux version, uptime, CPU load, memory, disk space, battery and
internet, plus the top 5 apps using the CPU.

Works on common distributions such as Ubuntu, Debian, Fedora and Linux Mint,
using only standard tools. Does not need root (sudo).
