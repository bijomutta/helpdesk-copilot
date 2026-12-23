#!/bin/bash
#
# health-check-linux.sh
# A simple health check for a Linux computer, for IT service desk work.
# Author: Bijo Joseph (helpdesk-copilot project, MIT licence)
#
# What it does:
#   Checks the Linux version, uptime, CPU load, memory, disk space,
#   battery and internet connection. Each check prints PASS, WARN or FAIL.
#   The results are also saved to a text file in the home folder so a
#   technician can attach it to a ticket.
#
# How to run it (in a terminal):
#   chmod +x health-check-linux.sh     (only needed the first time)
#   ./health-check-linux.sh
#
# Works on common distributions such as Ubuntu, Debian, Fedora and
# Linux Mint. It only reads information, changes nothing and does not
# need root (sudo).


# ---------------------------------------------------------------
# Settings
# ---------------------------------------------------------------

# The report file: saved in the home folder with the computer name and today's date.
COMPUTER_NAME=$(hostname)
REPORT_FILE="$HOME/health-report-$COMPUTER_NAME-$(date +%Y-%m-%d).txt"

# Counters for the summary at the end.
PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0


# ---------------------------------------------------------------
# Helper function: report
# Prints one result line on screen and adds it to the report file.
#   $1 = status (PASS, WARN, FAIL or INFO)
#   $2 = name of the check
#   $3 = what was found
# ---------------------------------------------------------------
report() {
    LINE="[$1] $2: $3"
    echo "$LINE"
    echo "$LINE" >> "$REPORT_FILE"

    # Add one to the matching counter.
    if [ "$1" = "PASS" ]; then PASS_COUNT=$((PASS_COUNT + 1)); fi
    if [ "$1" = "WARN" ]; then WARN_COUNT=$((WARN_COUNT + 1)); fi
    if [ "$1" = "FAIL" ]; then FAIL_COUNT=$((FAIL_COUNT + 1)); fi
}


# ---------------------------------------------------------------
# Start the report
# ---------------------------------------------------------------
echo "Linux health check for $COMPUTER_NAME" > "$REPORT_FILE"
echo "Date: $(date)" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

echo "Linux health check for $COMPUTER_NAME"
echo "-------------------------------------"


# ---------------------------------------------------------------
# Check 1: Linux version
# /etc/os-release holds the distribution name, for example
# PRETTY_NAME="Ubuntu 24.04 LTS". We take the text between the quotes.
# Support dates differ for every distribution, so this is information only.
# ---------------------------------------------------------------
if [ -f /etc/os-release ]; then
    DISTRO=$(grep "^PRETTY_NAME=" /etc/os-release | cut -d'"' -f2)
else
    DISTRO="unknown distribution"
fi
report "INFO" "Linux version" "$DISTRO, kernel $(uname -r)"


# ---------------------------------------------------------------
# Check 2: Uptime (days since the last restart)
# /proc/uptime starts with the number of seconds since the computer started.
# cut keeps the whole seconds (before the dot).
# ---------------------------------------------------------------
UPTIME_SECONDS=$(cut -d. -f1 /proc/uptime)
UPTIME_DAYS=$((UPTIME_SECONDS / 86400))     # 86400 seconds in a day

if [ "$UPTIME_DAYS" -ge 30 ]; then
    report "FAIL" "Uptime" "$UPTIME_DAYS days, restart the computer"
elif [ "$UPTIME_DAYS" -ge 7 ]; then
    report "WARN" "Uptime" "$UPTIME_DAYS days, a restart is recommended"
else
    report "PASS" "Uptime" "$UPTIME_DAYS days"
fi


# ---------------------------------------------------------------
# Check 3: CPU load
# The first number in /proc/loadavg is the 1-minute load average:
# how many tasks are waiting for the CPU. A load higher than the
# number of CPU cores (nproc) means the CPU is overloaded.
# ---------------------------------------------------------------
CORES=$(nproc)
LOAD=$(cut -d' ' -f1 /proc/loadavg)          # for example 0.42
LOAD_WHOLE=$(echo "$LOAD" | cut -d. -f1)     # whole number part, for example 0

if [ "$LOAD_WHOLE" -ge "$CORES" ]; then
    report "WARN" "CPU load" "load $LOAD on $CORES cores, the computer is busy"
else
    report "PASS" "CPU load" "load $LOAD on $CORES cores"
fi


# ---------------------------------------------------------------
# Check 4: Memory
# /proc/meminfo lists memory in kilobytes. MemAvailable is the memory
# that apps can still use. Available divided by total, times 100,
# gives the free percentage.
# ---------------------------------------------------------------
MEM_TOTAL=$(grep "^MemTotal:" /proc/meminfo | awk '{print $2}')
MEM_AVAILABLE=$(grep "^MemAvailable:" /proc/meminfo | awk '{print $2}')
MEM_FREE=$((MEM_AVAILABLE * 100 / MEM_TOTAL))

if [ "$MEM_FREE" -le 10 ]; then
    report "FAIL" "Memory" "only $MEM_FREE% free, close some apps"
elif [ "$MEM_FREE" -le 20 ]; then
    report "WARN" "Memory" "$MEM_FREE% free"
else
    report "PASS" "Memory" "$MEM_FREE% free"
fi


# ---------------------------------------------------------------
# Check 5: Disk space
# df -h shows disk usage. Line 2 is the main disk (/), column 5 is "% used".
# ---------------------------------------------------------------
DISK_USED=$(df -h / | awk 'NR==2 {print $5}' | tr -d '%')
DISK_FREE=$(df -h / | awk 'NR==2 {print $4}')

if [ "$DISK_USED" -ge 95 ]; then
    report "FAIL" "Disk space" "$DISK_USED% used, only $DISK_FREE free"
elif [ "$DISK_USED" -ge 85 ]; then
    report "WARN" "Disk space" "$DISK_USED% used, $DISK_FREE free"
else
    report "PASS" "Disk space" "$DISK_USED% used, $DISK_FREE free"
fi


# ---------------------------------------------------------------
# Check 6: Battery
# Laptops show their battery in /sys/class/power_supply, usually as BAT0.
# The "capacity" file holds the charge as a number, for example 87.
# ---------------------------------------------------------------
if [ -f /sys/class/power_supply/BAT0/capacity ]; then
    CHARGE=$(cat /sys/class/power_supply/BAT0/capacity)
    report "PASS" "Battery" "$CHARGE% charged"
else
    report "INFO" "Battery" "no battery (desktop or server)"
fi


# ---------------------------------------------------------------
# Check 7: Internet
# curl tries to load a small web page and gives back the HTTP code.
# 200 means the page loaded, so the internet and DNS are working.
# ---------------------------------------------------------------
HTTP_CODE=$(curl -s -o /dev/null -m 10 -w "%{http_code}" http://example.com)

if [ "$HTTP_CODE" = "200" ]; then
    report "PASS" "Internet" "example.com is reachable"
else
    report "FAIL" "Internet" "example.com could not be reached, check the network"
fi


# ---------------------------------------------------------------
# Check 8: Top 5 apps using the CPU (information only)
# ps lists the processes sorted by CPU use, highest first.
# We skip the header line and keep the next five.
# ---------------------------------------------------------------
echo "" | tee -a "$REPORT_FILE"
echo "Top 5 apps using the CPU:" | tee -a "$REPORT_FILE"
ps -eo pcpu,comm --sort=-pcpu | tail -n +2 | head -5 | tee -a "$REPORT_FILE"


# ---------------------------------------------------------------
# Summary
# tee shows the text on screen and also adds it to the report file.
# ---------------------------------------------------------------
echo "" | tee -a "$REPORT_FILE"
echo "Summary: $PASS_COUNT passed, $WARN_COUNT warnings, $FAIL_COUNT failed" | tee -a "$REPORT_FILE"
echo "Report saved to: $REPORT_FILE"
