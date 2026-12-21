#!/bin/bash
#
# 1. ABOUT THIS SCRIPT
#
# health-check-mac.sh - first-line device health check for macOS
# Part of helpdesk-copilot by Bijo Joseph. MIT licence.
#
# Runs the checks a service desk technician usually does first on a Mac and
# writes a self-contained HTML report that can be attached to a ticket.
#
# Compatibility: macOS 10.7 Lion (2011) to current releases, Intel and Apple
# silicon. Uses only tools that ship with macOS and Bash 3.2 syntax (the version
# Apple includes), so nothing needs to be installed. Does not need admin rights.
#
# Usage:
#   ./health-check-mac.sh                 run all checks, save the report on the Desktop
#   ./health-check-mac.sh --open          also open the report in the browser
#   ./health-check-mac.sh --offline       skip network checks
#   ./health-check-mac.sh --updates       also check Software Update (slow, needs internet)
#   ./health-check-mac.sh -o report.html  choose where to save the report
#
# Exit codes: 0 = no failures, 2 = at least one check failed, 1 = could not run.

# ==========================================================================
# 2. SETTINGS
# ==========================================================================
# VERSION: the version of this script, shown in the report footer.
# MIN_SUPPORTED_MAJOR: the oldest macOS version that still gets security
# updates. Anything older is marked as a Warning in the report.
VERSION="1.1.0"

# Oldest macOS major version that still receives regular Apple security updates.
# Apple usually supports the current release and the two before it.
# Last reviewed: December 2026 (macOS 27, 26 and 15 supported). Update yearly.
MIN_SUPPORTED_MAJOR=15

# ==========================================================================
# 3. READ THE OPTIONS TYPED AFTER THE SCRIPT NAME
# ==========================================================================
# Start with the default settings: report on the Desktop, network checks on,
# do not open the report, do not check for updates.
OUTPUT=""
OFFLINE=0
OPEN_REPORT=0
CHECK_UPDATES=0

# usage: prints the instructions from the header comment (used by --help).
usage() {
    sed -n '5,22p' "$0" | sed 's/^# \{0,1\}//'
}

# Go through each option the user typed (--open, --offline, --updates,
# -o file) and switch the matching setting on. Unknown options stop the
# script with an error.
while [ $# -gt 0 ]; do
    case "$1" in
        -o|--output) shift; OUTPUT="${1:-}" ;;
        --offline) OFFLINE=1 ;;
        --open) OPEN_REPORT=1 ;;
        --updates) CHECK_UPDATES=1 ;;
        -v|--version) echo "health-check-mac $VERSION"; exit 0 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1 (use --help)" >&2; exit 1 ;;
    esac
    shift
done

# ==========================================================================
# 4. MAKE SURE THIS IS A MAC
# ==========================================================================
# "Darwin" is the core of macOS; uname -s prints it on every Mac.
# On any other system, stop with a clear message, because the checks below
# use Mac-only commands. HC_ALLOW_NON_DARWIN=1 is only used by the automated
# tests, which run on Linux with fake Mac commands.
if [ "$(uname -s)" != "Darwin" ] && [ "${HC_ALLOW_NON_DARWIN:-0}" != "1" ]; then
    echo "This script is for macOS. Use the Windows or Linux version on other systems." >&2
    exit 1
fi

# ==========================================================================
# 5. WHERE THE RESULTS ARE STORED
# ==========================================================================
# Four lists hold one entry per check, like the columns of a table:
#   C_NAME   = name of the check        C_STATUS = pass, warn, fail or info
#   C_VALUE  = what was found          C_ADVICE = next step for the technician

C_NAME=(); C_STATUS=(); C_VALUE=(); C_ADVICE=()

# add_check: adds one row to the table. Every check calls it once at the end.
add_check() {  # name status value [advice]
    # The next free row number is the current number of rows.
    local i=${#C_NAME[@]}
    # Store the four parts of the row ($1 to $4 are what add_check was given).
    C_NAME[i]="$1"; C_STATUS[i]="$2"; C_VALUE[i]="$3"; C_ADVICE[i]="${4:-}"
}

# insert_check_at: like add_check, but puts the row at a given position
# (used to show the Network row before the DNS and Internet rows).
insert_check_at() {  # position name status value [advice]
    # Move every row from the end down to "pos" one place down, then write the
    # new row into the gap.
    local pos=$1 i=${#C_NAME[@]}
    shift
    while [ "$i" -gt "$pos" ]; do
        C_NAME[i]="${C_NAME[i-1]}"; C_STATUS[i]="${C_STATUS[i-1]}"
        C_VALUE[i]="${C_VALUE[i-1]}"; C_ADVICE[i]="${C_ADVICE[i-1]}"
        i=$((i - 1))
    done
    C_NAME[pos]="$1"; C_STATUS[pos]="$2"; C_VALUE[pos]="$3"; C_ADVICE[pos]="${4:-}"
}

# ==========================================================================
# 6. SMALL HELPER TOOLS
# ==========================================================================
# has: checks whether a command exists on this Mac (older Macs lack some).
has() { command -v "$1" >/dev/null 2>&1; }

# now_ms: current time in milliseconds, used to time the DNS lookup.
now_ms() {
    # perl (built into macOS) gives milliseconds; if it is missing, fall back to
    # whole seconds from "date" multiplied by 1000.
    perl -MTime::HiRes=time -e 'printf("%d\n", time()*1000)' 2>/dev/null || echo $(( $(date +%s) * 1000 ))
}

# calc and ge: maths with decimals such as 1.5, which Bash alone cannot do.
calc() { awk "BEGIN { printf \"%s\", $1 }"; }
ge()   { awk "BEGIN { exit !($1 >= $2) }"; }

# human_kb: turns raw sizes into readable ones, for example "72.4 GB".
human_kb() {  # kilobytes -> "12.3 GB"
    awk -v k="$1" 'BEGIN {
        split("KB MB GB TB", u, " "); i = 1
        while (k >= 1024 && i < 4) { k /= 1024; i++ }
        printf "%.1f %s", k, u[i] }'
}

# html_escape: makes text safe to place in the HTML report, so unusual
# characters cannot break the page.
html_escape() {
    printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'
}

# ==========================================================================
# 7. THE CHECKS
# ==========================================================================
# Every check follows the same pattern:
#   1. read a value from macOS
#   2. compare it with the limits
#   3. record Pass, Warning, Fail or Info with advice, using add_check
# If a command is missing or returns nothing, the check reports
# "Not available" instead of stopping the script.

# check_os: macOS version and name; Warning if Apple no longer supports it.
check_os() {
    # sw_vers prints the product name, version (for example 26.6.2) and build.
    local name ver build major minor label
    name=$(sw_vers -productName 2>/dev/null)
    ver=$(sw_vers -productVersion 2>/dev/null)
    build=$(sw_vers -buildVersion 2>/dev/null)
    if [ -z "$ver" ]; then
        add_check "macOS version" info "Could not read the macOS version"
        return
    fi
    # major = the part before the first dot (26), minor = the part after it (6).
    major=${ver%%.*}
    minor=$(echo "$ver" | cut -d. -f2)
    # Turn the version number into Apple's marketing name. Before macOS 11 the
    # name depended on the second number (10.15 = Catalina); since then on the first.
    case "$major.$minor" in
        10.7*) label="Lion" ;; 10.8*) label="Mountain Lion" ;; 10.9*) label="Mavericks" ;;
        10.10) label="Yosemite" ;; 10.11) label="El Capitan" ;; 10.12) label="Sierra" ;;
        10.13) label="High Sierra" ;; 10.14) label="Mojave" ;; 10.15) label="Catalina" ;;
        *) case "$major" in
               11) label="Big Sur" ;; 12) label="Monterey" ;; 13) label="Ventura" ;;
               14) label="Sonoma" ;; 15) label="Sequoia" ;; 26) label="Tahoe" ;;
               27) label="Golden Gate" ;; *) label="" ;;
           esac ;;
    esac
    # Text for the report, for example "macOS 26.6.2 Tahoe (build 25G83)".
    local value="${name:-macOS} $ver${label:+ $label} (build $build)"
    # Older than the oldest supported version -> Warning; otherwise Pass.
    # (10.x versions count as major 10, which is below any current minimum.)
    if [ "$major" -lt "$MIN_SUPPORTED_MAJOR" ] 2>/dev/null; then
        add_check "macOS version" warn "$value" \
            "This version no longer gets regular Apple security updates. Upgrade if the Mac supports it, or plan a replacement."
    else
        add_check "macOS version" pass "$value"
    fi
}

# check_device: model, chip and memory size (information only).
check_device() {
    # sysctl reads hardware facts: model, processor name and memory in bytes.
    local model cpu mem_bytes
    model=$(sysctl -n hw.model 2>/dev/null)
    cpu=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
    mem_bytes=$(sysctl -n hw.memsize 2>/dev/null)
    local mem=""
    # Convert memory from bytes to a readable size, if it was read.
    [ -n "$mem_bytes" ] && mem=", $(human_kb $((mem_bytes / 1024))) RAM"
    add_check "Device" info "${model:-Mac}${cpu:+, $cpu}$mem"
}

# check_uptime: days since the last restart; 7+ days Warning, 30+ days Fail.
check_uptime() {
    local boot now days
    # kern.boottime looks like "{ sec = 1797699472, usec = 0 }"; keep the number
    # after "sec =", which is the start time in seconds since 1970.
    boot=$(sysctl -n kern.boottime 2>/dev/null | sed -n 's/^{ sec = \([0-9][0-9]*\).*/\1/p')
    if [ -z "$boot" ]; then
        add_check "Uptime" info "Not available"
        return
    fi
    # Days since start = (now - boot time) / 86400 seconds per day.
    now=$(date +%s)
    days=$(calc "($now - $boot) / 86400")
    # Round to one decimal place for the report.
    local value; value="$(calc "int($days * 10 + 0.5) / 10") days"
    if ge "$days" 30; then
        add_check "Uptime" fail "$value" "Restart the Mac so pending updates and patches apply."
    elif ge "$days" 7; then
        add_check "Uptime" warn "$value" "Suggest a restart at the end of the day."
    else
        add_check "Uptime" pass "$value"
    fi
}

# check_cpu: how busy the processor is, compared with the number of cores.
check_cpu() {
    local load cores ratio
    # Load average = how many tasks want the CPU, averaged over the last minute.
    # It is compared per core: 1.0 per core means every core is fully busy.
    load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}')
    cores=$(sysctl -n hw.ncpu 2>/dev/null)
    if [ -z "$load" ] || [ -z "$cores" ]; then
        add_check "CPU load" info "Not available"
        return
    fi
    # Load per core decides the status: 1.5+ Fail, 0.8+ Warning.
    ratio=$(calc "$load / $cores")
    local value="load $load on $cores cores"
    if ge "$ratio" 1.5; then
        add_check "CPU load" fail "$value" "Something is using the CPU heavily. See Top processes below or Activity Monitor."
    elif ge "$ratio" 0.8; then
        add_check "CPU load" warn "$value" "CPU is busy; check Top processes below."
    else
        add_check "CPU load" pass "$value"
    fi
}

# check_memory: free memory; uses memory_pressure, or vm_stat on older Macs.
check_memory() {
    local total free_pct swap
    total=$(sysctl -n hw.memsize 2>/dev/null)
    # Newer macOS: memory_pressure reports the free percentage directly.
    if has memory_pressure; then
        free_pct=$(memory_pressure 2>/dev/null | awk -F': ' '/free percentage/ {gsub("%", "", $2); print $2}')
    fi
    # Older macOS: add up free, inactive and speculative memory pages from
    # vm_stat, multiply by the page size and compare with total memory.
    if [ -z "$free_pct" ] && has vm_stat && [ -n "$total" ]; then
        # Older macOS: free + inactive + speculative pages
        free_pct=$(vm_stat | awk -v total="$total" '
            /page size of/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) ps = $i }
            /Pages free/ || /Pages inactive/ || /Pages speculative/ { gsub("\\.", "", $NF); pages += $NF }
            END { if (ps == "") ps = 4096; printf "%d", pages * ps * 100 / total }')
    fi
    # Swap = memory moved to disk when RAM is full; shown for information.
    swap=$(sysctl -n vm.swapusage 2>/dev/null | sed -n 's/.*used = \([0-9.]*[MG]\).*/\1/p')
    if [ -z "$free_pct" ]; then
        add_check "Memory" info "Not available"
        return
    fi
    local value
    value="${free_pct}% free of $(human_kb $((total / 1024)))${swap:+, swap used $swap}"
    if [ "$free_pct" -le 10 ]; then
        add_check "Memory" fail "$value" "Memory is very low. Close heavy apps and browser tabs, then restart if it stays slow."
    elif [ "$free_pct" -le 20 ]; then
        add_check "Memory" warn "$value" "Memory is getting low; check which apps use the most in Activity Monitor."
    else
        add_check "Memory" pass "$value"
    fi
}

# check_disk: free disk space, judged by both percentage and gigabytes.
check_disk() {
    # Measure the main disk. On macOS 10.15+ user files live on the Data volume.
    local path="/" line total_kb avail_kb pct
    [ -d /System/Volumes/Data ] && path="/System/Volumes/Data"   # APFS data volume (10.15+)
    # df lists the disk size and free space in kilobytes; keep those two numbers.
    line=$(df -k "$path" 2>/dev/null | awk 'NR == 2 {print $2, $4}')
    total_kb=${line%% *}; avail_kb=${line##* }
    if [ -z "$total_kb" ] || [ "$total_kb" -eq 0 ] 2>/dev/null; then
        add_check "Disk space" info "Not available"
        return
    fi
    # Judge by both the percentage and the gigabytes left
    # (5242880 KB = 5 GB, 20971520 KB = 20 GB).
    pct=$(( avail_kb * 100 / total_kb ))
    local value
    value="$(human_kb "$avail_kb") free of $(human_kb "$total_kb") (${pct}%)"
    if [ "$pct" -le 5 ] || [ "$avail_kb" -lt 5242880 ]; then
        add_check "Disk space" fail "$value" "Very low space: macOS updates and apps may fail. Empty the Trash and clear Downloads; check Storage settings."
    elif [ "$pct" -le 15 ] || [ "$avail_kb" -lt 20971520 ]; then
        add_check "Disk space" warn "$value" "Disk is filling up; plan a clean-up."
    else
        add_check "Disk space" pass "$value"
    fi
}

# check_smart: whether the drive reports itself healthy (SMART status).
check_smart() {
    local status
    # diskutil reports the drive's own health test (SMART) for the first disk.
    status=$(diskutil info disk0 2>/dev/null | awk -F': *' '/SMART Status/ {print $2; exit}')
    case "$status" in
        Verified) add_check "Disk health (SMART)" pass "Verified" ;;
        Failing*) add_check "Disk health (SMART)" fail "$status" "The drive reports a failure. Back up now and arrange a repair." ;;
        "") add_check "Disk health (SMART)" info "Not reported by this disk" ;;
        *) add_check "Disk health (SMART)" info "$status" ;;
    esac
}

# check_battery: charge, cycle count and condition; Info on desktop Macs.
check_battery() {
    local batt pct state cycles condition
    # pmset shows the battery charge; desktop Macs have no "InternalBattery" line.
    batt=$(pmset -g batt 2>/dev/null)
    if ! echo "$batt" | grep -q "InternalBattery"; then
        add_check "Battery" info "No battery (desktop Mac)"
        return
    fi
    # Pick out the charge (87%) and the state (charging / discharging).
    pct=$(echo "$batt" | grep -o '[0-9]*%' | head -1)
    state=$(echo "$batt" | sed -n 's/.*%; \([^;]*\);.*/\1/p' | head -1)
    # system_profiler gives the cycle count and Apple's own condition rating.
    local power; power=$(system_profiler SPPowerDataType 2>/dev/null)
    cycles=$(echo "$power" | awk -F': ' '/Cycle Count/ {print $2; exit}')
    condition=$(echo "$power" | awk -F': ' '/Condition/ {print $2; exit}')
    local value="$pct${state:+ ($state)}${cycles:+, $cycles cycles}${condition:+, condition: $condition}"
    # Apple's rating decides the status: Normal = Pass, Service / Replace = Fail.
    case "$condition" in
        Normal|Good|"") add_check "Battery" pass "$value" ;;
        "Service Battery"|"Replace Now"|Poor) add_check "Battery" fail "$value" "Battery needs service; arrange a replacement." ;;
        *) add_check "Battery" warn "$value" "Battery is wearing out; plan a replacement." ;;
    esac
}

# check_gateway: finds the router (gateway) and pings it. The Network row
# itself is written in section 8, after the internet check.
check_gateway() {
    local route
    # The default route shows which router (gateway) and connection are in use.
    route=$(route -n get default 2>/dev/null)
    GW=$(echo "$route" | awk '/gateway:/ {print $2}')
    GW_IFACE=$(echo "$route" | awk '/interface:/ {print $2}')
    GW_ANSWERS=0
    # Send one ping to the router, waiting up to 2 seconds.
    if [ -n "$GW" ] && ping -c 1 -t 2 "$GW" >/dev/null 2>&1; then
        GW_ANSWERS=1
    fi
}

# check_dns: whether website names resolve to addresses, and how fast.
check_dns() {
    # Time how long it takes to look up example.com.
    local host="example.com" start end ip
    start=$(now_ms)
    ip=$(dscacheutil -q host -a name "$host" 2>/dev/null | awk '/ip_address/ {print $2; exit}')
    end=$(now_ms)
    if [ -z "$ip" ]; then
        add_check "DNS lookup" fail "$host could not be resolved" "Check DNS settings, VPN or proxy; try another network."
        return
    fi
    local ms=$(( end - start ))
    if [ "$ms" -gt 500 ]; then
        add_check "DNS lookup" warn "$host -> $ip in ${ms} ms" "DNS is slow; check the DNS server or VPN."
    else
        add_check "DNS lookup" pass "$host -> $ip in ${ms} ms"
    fi
}

# check_internet: whether the Apple test page can be reached, and how fast.
check_internet() {
    # Plain HTTP on purpose: older macOS versions cannot use modern HTTPS settings.
    # Download Apple's test page; curl reports the status code and the time taken.
    # Code 200 means it loaded.
    local url="http://captive.apple.com/hotspot-detect.html" out code secs
    out=$(curl -s -o /dev/null -m 8 -w '%{http_code} %{time_total}' "$url" 2>/dev/null)
    code=${out%% *}; secs=${out##* }
    if [ "$code" != "200" ]; then
        ONLINE=0
        add_check "Internet" fail "No response from Apple test page (code ${code:-none})" \
            "Check the connection, proxy or captive portal (hotel / guest Wi-Fi login page)."
        return
    fi
    ONLINE=1
    local ms; ms=$(calc "int($secs * 1000)")
    if ge "$secs" 1.5; then
        add_check "Internet" warn "Reached Apple test page in ${ms} ms" "Connection is slow."
    else
        add_check "Internet" pass "Reached Apple test page in ${ms} ms"
    fi
}

# check_updates: macOS updates waiting (only with --updates, because it is slow).
check_updates() {
    local out count
    # Ask Software Update for the list of available updates (slow).
    out=$(softwareupdate -l 2>&1)
    if echo "$out" | grep -qi "No new software available"; then
        add_check "Software updates" pass "macOS and Apple apps are up to date"
        return
    fi
    # Each available update is listed on a line starting with "*".
    count=$(echo "$out" | grep -c '^ *\* ')
    if [ "$count" -gt 0 ]; then
        add_check "Software updates" warn "$count update(s) available" "Install updates from Software Update and restart."
    else
        add_check "Software updates" info "Could not check (needs internet access)"
    fi
}

# check_top_processes: the five apps using the most CPU (information only).
check_top_processes() {
    local top
    # ps lists every process sorted by CPU use (-r); keep the top five, show
    # only the app name (not its full path) and the CPU percentage.
    top=$(ps -Aro pcpu,comm 2>/dev/null | awk 'NR > 1 && NR <= 6 {
            n = $2; for (i = 3; i <= NF; i++) n = n " " $i
            sub(".*/", "", n); printf "%s%s %s%%", (NR > 2 ? "; " : ""), n, $1 }')
    add_check "Top processes (CPU)" info "${top:-Not available}"
}

# ==========================================================================
# 8. RUN THE CHECKS
# ==========================================================================
# Network checks are skipped with --offline; the update check runs only
# with --updates.

check_os
check_device
check_uptime
check_cpu
check_memory
check_disk
check_smart
check_battery
if [ "$OFFLINE" -eq 0 ]; then
    check_gateway
    NET_POS=${#C_NAME[@]}
    check_dns
    check_internet
    # Decide the Network row now that we know whether the internet works,
    # because many routers and VPNs ignore ping even when everything works.
    if [ -z "$GW" ]; then
        insert_check_at "$NET_POS" "Network" fail "No default route" \
            "Not connected. Check Wi-Fi or the cable, then turn Wi-Fi off and on."
    elif [ "$GW_ANSWERS" -eq 1 ]; then
        insert_check_at "$NET_POS" "Network" pass "Connected on $GW_IFACE, router $GW responds"
    elif [ "$ONLINE" -eq 1 ]; then
        insert_check_at "$NET_POS" "Network" pass \
            "Connected on $GW_IFACE, router $GW ignores ping (normal for many routers and VPNs); internet works"
    else
        insert_check_at "$NET_POS" "Network" warn "Connected on $GW_IFACE, router $GW did not answer" \
            "Restart the router or reconnect to the network."
    fi
fi
[ "$CHECK_UPDATES" -eq 1 ] && check_updates
check_top_processes

# ==========================================================================
# 9. PREPARE THE SUMMARY
# ==========================================================================
# Get the computer name and time, and choose where to save the report.
HOST=$(hostname -s 2>/dev/null || hostname)
STAMP=$(date '+%Y-%m-%d %H:%M')
if [ -z "$OUTPUT" ]; then
    DIR="$HOME/Desktop"; [ -d "$DIR" ] || DIR="."
    OUTPUT="$DIR/health-report-$HOST-$(date +%Y%m%d-%H%M).html"
fi

# Count passes, warnings and failures, then set the overall status:
# any Fail = Fail; otherwise any Warning = Warning; otherwise Pass.
# Go through every status and add up the passes, warnings and failures.
N_PASS=0; N_WARN=0; N_FAIL=0
for s in "${C_STATUS[@]}"; do
    case "$s" in pass) N_PASS=$((N_PASS + 1)) ;; warn) N_WARN=$((N_WARN + 1)) ;; fail) N_FAIL=$((N_FAIL + 1)) ;; esac
done
if [ "$N_FAIL" -gt 0 ]; then OVERALL=fail; elif [ "$N_WARN" -gt 0 ]; then OVERALL=warn; else OVERALL=pass; fi

# color and label: the colour and the word shown for each status.
color() { case "$1" in pass) echo "#1f7a4d" ;; warn) echo "#b26a00" ;; fail) echo "#b42318" ;; *) echo "#475467" ;; esac; }
label() { case "$1" in pass) echo "Pass" ;; warn) echo "Warning" ;; fail) echo "Fail" ;; *) echo "Info" ;; esac; }

# ==========================================================================
# 10. WRITE THE HTML REPORT
# ==========================================================================
# Part 1 writes the top of the page (styles, title, summary cards).
# The loop adds one table row per check. Part 2 closes the page.
# Everything inside { } is saved to the report file.
{
cat <<EOF
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Health check - $(html_escape "$HOST")</title>
<style>
body{font:15px/1.5 -apple-system,Helvetica,Arial,sans-serif;margin:0;background:#f6f7f9;color:#101828}
main{max-width:980px;margin:0 auto;padding:28px 20px}
h1{font-size:26px;margin:0 0 4px}.meta{color:#475467;margin:0 0 18px}
.cards{margin-bottom:18px}.card{display:inline-block;background:#fff;border:1px solid #e4e7ec;border-radius:10px;padding:12px 16px;min-width:110px;margin:0 8px 8px 0}
.card b{display:block;font-size:24px}
table{width:100%;border-collapse:collapse;background:#fff;border:1px solid #e4e7ec}
th,td{text-align:left;padding:10px 12px;border-bottom:1px solid #eef0f3;vertical-align:top}
th{background:#f2f4f7;font-size:13px;color:#344054}
.tag{color:#fff;border-radius:99px;padding:2px 10px;font-size:12px;font-weight:bold;white-space:nowrap}
footer{color:#667085;font-size:13px;margin-top:14px}
</style></head><body><main>
<h1>Mac health check: $(html_escape "$HOST")</h1>
<p class="meta">Generated $(html_escape "$STAMP") &middot; overall:
<span class="tag" style="background:$(color $OVERALL)">$(label $OVERALL)</span></p>
<div class="cards">
<div class="card"><b style="color:$(color pass)">$N_PASS</b>passed</div>
<div class="card"><b style="color:$(color warn)">$N_WARN</b>warnings</div>
<div class="card"><b style="color:$(color fail)">$N_FAIL</b>failed</div>
</div>
<table><thead><tr><th>Check</th><th>Status</th><th>Result</th><th>Next step</th></tr></thead><tbody>
EOF
i=0
while [ "$i" -lt "${#C_NAME[@]}" ]; do
    printf '<tr><td>%s</td><td><span class="tag" style="background:%s">%s</span></td><td>%s</td><td>%s</td></tr>\n' \
        "$(html_escape "${C_NAME[$i]}")" "$(color "${C_STATUS[$i]}")" "$(label "${C_STATUS[$i]}")" \
        "$(html_escape "${C_VALUE[$i]}")" "$(html_escape "${C_ADVICE[$i]}")"
    i=$((i + 1))
done
cat <<EOF
</tbody></table>
<footer>health-check-mac $VERSION, part of helpdesk-copilot. Read-only checks; no data leaves this Mac.</footer>
</main></body></html>
EOF
} > "$OUTPUT" || { echo "Could not write the report to $OUTPUT" >&2; exit 1; }

# ==========================================================================
# 11. TERMINAL SUMMARY AND FINISH
# ==========================================================================
# Print a short version in Terminal, one line per check.
echo "Mac health check: $HOST ($N_PASS passed, $N_WARN warnings, $N_FAIL failed)"
i=0
while [ "$i" -lt "${#C_NAME[@]}" ]; do
    case "${C_STATUS[$i]}" in pass) m="OK  " ;; warn) m="WARN" ;; fail) m="FAIL" ;; *) m="INFO" ;; esac
    echo "  [$m] ${C_NAME[$i]}: ${C_VALUE[$i]}"
    i=$((i + 1))
done
echo "Report saved: $OUTPUT"

# Open the report in the browser if --open was used.
# Exit code 2 means at least one check failed; 0 means none failed.
[ "$OPEN_REPORT" -eq 1 ] && has open && open "$OUTPUT"
[ "$N_FAIL" -gt 0 ] && exit 2
exit 0
