#!/bin/bash
#
# health-check-mac.sh
# A simple health check for a Mac, for IT service desk work.
# Author: Bijo Joseph (helpdesk-copilot project, MIT licence)
#
# What it does:
#   Checks the macOS version, uptime, CPU load, memory, disk space,
#   battery and internet connection. Each check prints PASS, WARN or FAIL.
#   The results are also saved to a text file on the Desktop so a
#   technician can attach it to a ticket.
#
# How to run it (in Terminal):
#   chmod +x health-check-mac.sh     (only needed the first time)
#   ./health-check-mac.sh
#
# It only reads information. It does not change anything on the Mac
# and it does not need an admin password.


# ---------------------------------------------------------------
# Settings
# ---------------------------------------------------------------

# The report file: saved on the Desktop with the computer name and today's date.
COMPUTER_NAME=$(hostname -s)
REPORT_FILE="$HOME/Desktop/health-report-$COMPUTER_NAME-$(date +%Y-%m-%d).txt"

# If there is no Desktop folder (for example on a server), save it here instead.
if [ ! -d "$HOME/Desktop" ]; then
    REPORT_FILE="health-report-$COMPUTER_NAME-$(date +%Y-%m-%d).txt"
fi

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
echo "Mac health check for $COMPUTER_NAME" > "$REPORT_FILE"
echo "Date: $(date)" >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

echo "Mac health check for $COMPUTER_NAME"
echo "-----------------------------------"


# ---------------------------------------------------------------
# Check 1: macOS version
# sw_vers prints the version, for example 26.6.2.
# Apple gives security updates to roughly the newest three versions,
# so anything older than version 15 gets a warning.
# ---------------------------------------------------------------
VERSION=$(sw_vers -productVersion)
MAJOR=$(echo "$VERSION" | cut -d. -f1)     # the first number, for example 26

if [ "$MAJOR" -ge 15 ]; then
    report "PASS" "macOS version" "$VERSION"
else
    report "WARN" "macOS version" "$VERSION is no longer updated by Apple, plan an upgrade"
fi


# ---------------------------------------------------------------
# Check 2: Uptime (days since the last restart)
# kern.boottime gives the start time in seconds, like "{ sec = 1797699472, ... }".
# awk picks out the number after "sec =".
# ---------------------------------------------------------------
BOOT_TIME=$(sysctl -n kern.boottime | awk '{print $4}' | tr -d ',')
NOW=$(date +%s)
UPTIME_DAYS=$(( (NOW - BOOT_TIME) / 86400 ))     # 86400 seconds in a day

if [ "$UPTIME_DAYS" -ge 30 ]; then
    report "FAIL" "Uptime" "$UPTIME_DAYS days, restart the Mac"
elif [ "$UPTIME_DAYS" -ge 7 ]; then
    report "WARN" "Uptime" "$UPTIME_DAYS days, a restart is recommended"
else
    report "PASS" "Uptime" "$UPTIME_DAYS days"
fi


# ---------------------------------------------------------------
# Check 3: CPU load
# The load average is how many tasks are waiting for the CPU.
# We compare the 1-minute load with the number of CPU cores:
# a load higher than the number of cores means the CPU is overloaded.
# ---------------------------------------------------------------
CORES=$(sysctl -n hw.ncpu)
LOAD=$(sysctl -n vm.loadavg | awk '{print $2}')      # 1-minute load, for example 2.15
LOAD_WHOLE=$(echo "$LOAD" | cut -d. -f1)             # whole number part, for example 2

if [ "$LOAD_WHOLE" -ge "$CORES" ]; then
    report "WARN" "CPU load" "load $LOAD on $CORES cores, the Mac is busy"
else
    report "PASS" "CPU load" "load $LOAD on $CORES cores"
fi


# ---------------------------------------------------------------
# Check 4: Memory
# memory_pressure prints a line like "System-wide memory free percentage: 42%".
# We keep only the number.
# ---------------------------------------------------------------
MEM_FREE=$(memory_pressure | grep "free percentage" | awk '{print $5}' | tr -d '%')

if [ -z "$MEM_FREE" ]; then
    report "INFO" "Memory" "could not be read on this macOS version"
elif [ "$MEM_FREE" -le 10 ]; then
    report "FAIL" "Memory" "only $MEM_FREE% free, close some apps"
elif [ "$MEM_FREE" -le 20 ]; then
    report "WARN" "Memory" "$MEM_FREE% free"
else
    report "PASS" "Memory" "$MEM_FREE% free"
fi


# ---------------------------------------------------------------
# Check 5: Disk space
# df -h shows disk usage. Line 2 is the disk, column 5 is "% used".
# On macOS 10.15 and later, user files live on a separate "Data"
# volume, so we measure that one when it exists.
# ---------------------------------------------------------------
DISK="/"
if [ -d "/System/Volumes/Data" ]; then
    DISK="/System/Volumes/Data"
fi
DISK_USED=$(df -h "$DISK" | awk 'NR==2 {print $5}' | tr -d '%')
DISK_FREE=$(df -h "$DISK" | awk 'NR==2 {print $4}')

if [ "$DISK_USED" -ge 95 ]; then
    report "FAIL" "Disk space" "$DISK_USED% used, only $DISK_FREE free"
elif [ "$DISK_USED" -ge 85 ]; then
    report "WARN" "Disk space" "$DISK_USED% used, $DISK_FREE free"
else
    report "PASS" "Disk space" "$DISK_USED% used, $DISK_FREE free"
fi


# ---------------------------------------------------------------
# Check 6: Battery
# pmset shows the battery charge. Desktop Macs have no battery.
# system_profiler shows Apple's own condition rating, for example "Normal".
# ---------------------------------------------------------------
if pmset -g batt | grep -q "InternalBattery"; then
    CHARGE=$(pmset -g batt | grep -o '[0-9]*%' | head -1)
    CONDITION=$(system_profiler SPPowerDataType | grep "Condition" | awk -F': ' '{print $2}')

    if [ "$CONDITION" = "Normal" ] || [ -z "$CONDITION" ]; then
        report "PASS" "Battery" "$CHARGE charged, condition ${CONDITION:-not shown}"
    else
        report "WARN" "Battery" "$CHARGE charged, condition $CONDITION, plan a replacement"
    fi
else
    report "INFO" "Battery" "no battery (desktop Mac)"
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
    report "FAIL" "Internet" "example.com could not be reached, check Wi-Fi or the network"
fi


# ---------------------------------------------------------------
# Check 8: Top 5 apps using the CPU (information only)
# ps lists the processes sorted by CPU use (-r). We skip the header
# line and keep the next five.
# ---------------------------------------------------------------
echo "" | tee -a "$REPORT_FILE"
echo "Top 5 apps using the CPU:" | tee -a "$REPORT_FILE"
ps -Ao pcpu,comm -r | tail -n +2 | head -5 | tee -a "$REPORT_FILE"


# ---------------------------------------------------------------
# Summary
# tee shows the text on screen and also adds it to the report file.
# ---------------------------------------------------------------
echo "" | tee -a "$REPORT_FILE"
echo "Summary: $PASS_COUNT passed, $WARN_COUNT warnings, $FAIL_COUNT failed" | tee -a "$REPORT_FILE"
echo "Report saved to: $REPORT_FILE"
