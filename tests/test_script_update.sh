#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export TMPDIR="$tmp/downloads"
VERSION_CACHE_DIR="$tmp/cache"
mkdir -p "$TMPDIR" "$VERSION_CACHE_DIR"
script="$root/vless-server.sh"
# Exercise the real menu action, redirecting both install targets into the fixture.
awk '/^readonly (SCRIPT_RAW_URL|CURL_TIMEOUT_FAST|CURL_TIMEOUT_NORMAL|CURL_TIMEOUT_DOWNLOAD|VERSION_CACHE_TTL|SCRIPT_VERSION_CACHE_FILE)=/ {print}
    /^(_get_file_mtime|_init_version_cache|_is_cache_fresh|_script_check_url|_extract_script_version|_fetch_script_tmp|_refresh_script_version|_version_gt|_check_script_update_async|_get_script_update_info|do_update)\(\) \{/ {on=1}
    on {print} on && /^}$/ {on=0}' "$script" |
    sed 's|/usr/local/bin/vless-server.sh|$tmp/system.sh|g; s|readlink -f "$0"|readlink -f "$tmp/current.sh"|g' > "$tmp/functions.sh"
source "$tmp/functions.sh"
VERSION=3.5.9
W='' G='' C='' D='' NC=''
_header() { :; }
_line() { :; }
_info() { :; }
_ok() { echo "OK: $1"; }
_err() { echo "ERROR: $1"; }
fixture() {
    printf '#!/bin/bash\nreadonly VERSION="%s"\nmain_menu() { :; }\n' "$1"
}
curl() {
    local out='' range=''
    while (( $# > 1 )); do
        case $1 in
            -o) out=$2; shift ;;
            --range) range=$2; shift ;;
        esac
        shift
    done
    [[ $1 == "$SCRIPT_RAW_URL"\?* ]] || return 1
    echo "$1" >> "$tmp/requests"
    if [[ $range == 0-4095 && -z $out ]]; then
        [[ -f $tmp/remote ]] || return 22
        head -c 4096 "$tmp/remote"
    elif [[ -z $range && -n $out ]]; then
        [[ -f $tmp/download ]] || return 22
        cp "$tmp/download" "$out"
    else
        return 1
    fi
}
fixture "$VERSION" > "$tmp/current.sh"
cp "$tmp/current.sh" "$tmp/system.sh"
fixture 3.5.10 > "$tmp/remote"
echo 3.5.8 > "$SCRIPT_VERSION_CACHE_FILE"
_check_script_update_async
wait
[[ ! -e $tmp/requests ]]
for age in 0 3700; do
    echo 3.5.8 > "$SCRIPT_VERSION_CACHE_FILE"
    touch -d "@$(( $(date +%s) - age ))" "$SCRIPT_VERSION_CACHE_FILE"
    do_update <<< n > "$tmp/menu"
    grep -Fq 'v3.5.10' "$tmp/menu"
    [[ $(_get_script_update_info) == 3.5.10 ]]
    [[ -z $(ls -A "$TMPDIR") ]]
done
[[ $(wc -l < "$tmp/requests") == 2 ]]
# An expired notification must disappear, and the background check must refresh it.
touch -d "@$(( $(date +%s) - 3700 ))" "$SCRIPT_VERSION_CACHE_FILE"
if _get_script_update_info; then exit 1; fi
fixture 3.5.11 > "$tmp/remote"
_check_script_update_async
wait
[[ $(_get_script_update_info) == 3.5.11 ]]
for failure in network html invalid; do
    case $failure in
        network) rm -f "$tmp/remote" ;;
        html) echo 'Bad Gateway' > "$tmp/remote" ;;
        invalid) fixture 'invalid' > "$tmp/remote" ;;
    esac
    if do_update <<< y > "$tmp/menu" 2>&1; then exit 1; fi
    grep -q '^ERROR:' "$tmp/menu"
    [[ $(_get_script_update_info) == 3.5.11 && -z $(ls -A "$TMPDIR") ]]
done
for ver in 3.5.9 3.5.8; do
    fixture "$ver" > "$tmp/remote"
    do_update <<< y > "$tmp/menu"
    [[ $(cat "$SCRIPT_VERSION_CACHE_FILE") == "$ver" ]]
done
fixture 3.5.10 > "$tmp/remote"
do_update </dev/null > "$tmp/menu"
[[ ! -e $tmp/current.sh.bak && -z $(ls -A "$TMPDIR") ]]
# A failed transfer, a different version, or a broken file cannot replace the script.
for failure in transfer mismatch syntax; do
    case $failure in
        transfer) rm -f "$tmp/download" ;;
        mismatch) fixture 3.5.8 > "$tmp/download" ;;
        syntax) cp "$tmp/remote" "$tmp/download"; echo 'if true; then' >> "$tmp/download" ;;
    esac
    if do_update <<< y > "$tmp/menu" 2>&1; then exit 1; fi
    grep -q '^ERROR:' "$tmp/menu"
    fixture 3.5.9 | cmp - "$tmp/current.sh"
    [[ ! -e $tmp/current.sh.bak && -z $(ls -A "$TMPDIR") ]]
done
cp "$tmp/remote" "$tmp/download"
: > "$tmp/requests"
(do_update <<< y) > "$tmp/menu"
[[ $(wc -l < "$tmp/requests") == 2 && $(sort -u "$tmp/requests" | wc -l) == 1 ]]
fixture 3.5.9 | cmp - "$tmp/current.sh.bak"
cmp "$tmp/remote" "$tmp/current.sh"
cmp "$tmp/remote" "$tmp/system.sh"
echo 'Script update cache, validation and install tests passed'
