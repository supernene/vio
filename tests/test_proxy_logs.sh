#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
CFG="$tmp/config"
XRAY_LOG_DIR="$tmp/xray"
SINGBOX_LOG_DIR="$tmp/sing-box"
mkdir -p "$CFG" "$XRAY_LOG_DIR" "$SINGBOX_LOG_DIR"
script="$root/vless-server.sh"
for fn in _rotate_proxy_log _cleanup_proxy_logs _proxy_log_cron show_service_logs show_logs _show_proxy_log_history; do
    awk -v fn="$fn" '$0 == fn "() {" {on=1} on {print} on && $0 == "}" {exit}' "$script" >> "$tmp/functions.sh"
done
source "$tmp/functions.sh"
clock=$(command date +%s)
fixture_day=20270228
date() {
    case $1 in
        +%s) echo "$clock" ;;
        +%Y%m%d) echo "$fixture_day" ;;
        *) return 1 ;;
    esac
}
crontab() {
    case $1 in
        -l)
            if [[ -e $tmp/fail ]]; then echo 'read error' >&2; return 1; fi
            if [[ ! -f $tmp/cron ]]; then echo 'no crontab for root' >&2; return 1; fi
            cat "$tmp/cron" ;;
        -) cat > "$tmp/cron" ;;
        *) return 1 ;;
    esac
}
xa="$XRAY_LOG_DIR/access.log"
xe="$XRAY_LOG_DIR/error.log"
sa="$SINGBOX_LOG_DIR/access.log"
jq -n --arg a "$xa" --arg e "$xe" '{log:{access:$a,error:$e}}' > "$CFG/config.json"
jq -n --arg a "$sa" '{log:{output:$a}}' > "$CFG/singbox.json"
for f in "$xa" "$xe" "$sa" "$tmp/custom.log"; do echo keep > "$f"; done
# Use file logs when available and fall back to the journal on old installations.
W='' NC='' G='' C='' DISTRO=debian
_header() { :; }
_line() { :; }
_pause() { :; }
get_installed_protocols() { echo 'vless anytls'; }
get_xray_protocols() { echo vless; }
get_singbox_protocols() { echo anytls; }
get_standalone_protocols() { :; }
journalctl() { echo "journal:$2"; }
show_service_logs <<< 1 > "$tmp/menu"
grep -Fq "$xa:" "$tmp/menu"
grep -Fq "$xe:" "$tmp/menu"
show_service_logs <<< 2 > "$tmp/menu"
grep -Fq "$sa:" "$tmp/menu"
mv "$sa" "$tmp/old.log"
show_service_logs <<< 2 > "$tmp/menu"
grep -Fq 'journal:vless-singbox' "$tmp/menu"
mv "$tmp/old.log" "$sa"
# Migrate the previous hourly job in place. Installation must not rotate logs.
echo '17 * * * * /bin/bash /old --cleanup-proxy-logs # vio-proxy-log-cleanup' > "$tmp/cron"
echo '0 2 * * * other-job' >> "$tmp/cron"
_proxy_log_cron install "$script"
_proxy_log_cron install "$script"
grep -Eq '^0 4 \* \* \* /bin/bash .* --cleanup-proxy-logs # vio-proxy-log-cleanup$' "$tmp/cron"
[[ $(wc -l < "$tmp/cron") -eq 2 && $(cat "$sa") == keep ]]
exec 8>>"$sa"
_cleanup_proxy_logs
for f in "$xa" "$xe" "$sa"; do
    [[ -f $f && ! -s $f && $(cat "$f.vio-$fixture_day") == keep ]]
done
echo continued >&8
exec 8>&-
_cleanup_proxy_logs
[[ $(cat "$sa") == continued && $(cat "$sa.vio-$fixture_day") == keep ]]
show_logs <<< $'5\n3' > "$tmp/menu"
grep -Fq "$sa.vio-$fixture_day" "$tmp/menu"
grep -Fxq keep "$tmp/menu"

# Cross a month boundary. A failed copy must leave the live file intact.
fixture_day=20270301
touch -d "@$((clock-35*86400))" "$sa.vio-20270125"
cat() { return 1; }
if _cleanup_proxy_logs; then exit 1; fi
unset -f cat
[[ ! -e $sa.vio-20270125 ]]
[[ $(cat "$sa") == continued && ! -e $sa.vio-$fixture_day ]]
_cleanup_proxy_logs
[[ $(cat "$sa.vio-$fixture_day") == continued && ! -s $sa && ! -e $xe.vio-$fixture_day ]]

# Append through the active file immediately after the initial copy.
echo first > "$xa"
cat() { command cat "$@"; echo second >> "$xa"; }
_rotate_proxy_log "$xa" "$fixture_day" 0
unset -f cat
[[ ! -s $xa && $(cat "$xa.vio-$fixture_day") == $'first\nsecond' ]]

# Simulate missing runs and a one-second difference at the retention boundary.
clock=$(command date +%s)
for f in "$xa" "$xe" "$sa"; do
    touch -d "@$((clock-30*86400))" "$f.vio-20270228"
done
touch -d "@$((clock-30*86400+1))" "$sa.vio-20270301"
echo untouched > "$xa.vio-personal"
touch -d "@$((clock-40*86400))" "$xa.vio-personal"
fixture_day=20270330
echo current > "$xa"
_cleanup_proxy_logs
for f in "$xa" "$xe" "$sa"; do [[ ! -e $f.vio-20270228 ]]; done
[[ $(cat "$sa.vio-20270301") == continued && $(cat "$xa.vio-$fixture_day") == current ]]
[[ $(cat "$xa.vio-personal") == untouched ]]
clock=$((clock+3*86400))
fixture_day=20270402
_cleanup_proxy_logs
[[ ! -e $sa.vio-20270301 && $(cat "$xa.vio-20270330") == current ]]

# Never truncate a custom log or a hard link to another file.
jq -n --arg a "$tmp/custom.log" '{log:{output:$a}}' > "$CFG/singbox.json"
rm -- "$xe"
ln "$tmp/custom.log" "$xe"
echo unmanaged > "$sa"
_cleanup_proxy_logs
[[ $(cat "$sa") == unmanaged && $(cat "$tmp/custom.log") == keep ]]
touch "$tmp/fail"
if _proxy_log_cron remove; then exit 1; fi
[[ $(wc -l < "$tmp/cron") -eq 2 ]]
rm -- "$tmp/fail"
_proxy_log_cron remove
[[ $(cat "$tmp/cron") == '0 2 * * * other-job' ]]
echo 'Proxy log cleanup and cron tests passed'
