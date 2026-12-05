#!/bin/bash
###########################################################################
# Script:       check_scsi_temp.sh
# Author:       Homer Li
# Date:         2026-03-16
# Description:  Check SCSI device temperatures with cache
# Dependencies: lsscsi, smartctl, timeout, stat
###########################################################################

usage() {
    echo "ver: 20250316"
    echo "Usage: $0 [timeout_seconds]"
    echo "  timeout: Cache refresh interval in seconds (default: 3600)"
}

check_cmd() {
    command -v "$1" >/dev/null 2>&1 || { echo "Please install $1"; exit 1; }
}

export TIME_NOW=$(date +%s)
export STAT_PATH="/dev/shm/nrpe_stat_3719497dd5a473e8"
[[ ! -d "$STAT_PATH/smart" ]] && mkdir -p "$STAT_PATH/smart"

checkscsi_all() {
    : > "${STAT_PATH}/smart.txt"
    : > "${STAT_PATH}/smart/sdnotalong"
    rm -f "${STAT_PATH}/smart_failed"
    lsscsi -gis 2>/dev/null | grep -E '35000|358ce' > ${STAT_PATH}/lsscsi.log

    local count=0
    while read device; do
        if [[ "$device" =~ "/dev/sd" ]]; then
            timeout 10 smartctl -A "$device" > "${STAT_PATH}/smart/$(basename $device)" 2>> "${STAT_PATH}/smart_failed" &
            ((count++))
        fi
    done < <(awk '{print $(NF-3)}' ${STAT_PATH}/lsscsi.log)

    wait


    if ! grep "Current Drive Temperature" ${STAT_PATH}/smart/sd* | sort -t " " -k4 -nr > ${STAT_PATH}/smart.txt; then
        echo -n " not get the Current Drive Temperature; "
        return 2
    fi

    if [[ -s "${STAT_PATH}/smart_failed" ]]; then
        echo -n "smart failed: ${STAT_PATH}/smart_failed; "
        return 2
    fi
}

is_cache_valid() {
    local cache_file="$1"
    local max_age="$2"

    if [[ -s "$cache_file" ]]; then
        local stat_time
        stat_time=$(stat -c%Y "$cache_file" 2>/dev/null)
        if [[ -n "$stat_time" ]]; then
            local diff=$((TIME_NOW - stat_time))
            [[ $diff -le $max_age ]] && return 0
        fi
    fi
    return 1
}

checkscsi_top() {
    local cache_file="${STAT_PATH}/smart.txt"
    local max_age="$1"

    if ! is_cache_valid "$cache_file" "$max_age"; then
	if ! checkscsi_all; then
		return 2
	fi

        if [[ ! -s "$cache_file" ]]; then
            echo -n " smart data collection failed; "
            return 2
        fi
    fi

    while read line; do
        [[ -z "$line" ]] && continue
        local dev_name
        dev_name=$(basename "$line")
        local dev_info
        dev_info=$(timeout 10 smartctl -A "/dev/$dev_name" 2>/dev/null | grep "Current Drive Temperature")

        if ! echo "$dev_info" | grep -q "Current Drive Temperature"; then
            echo -n " not detect dev:$dev_name; "
            return 2
        fi

        local temp
        temp=$(echo "$dev_info" | awk '{print $4}')
        if [[ -n "$temp" ]]; then
            if [[ $temp -gt 65 ]] || [[ $temp -lt 9 ]]; then
                echo -n " $dev_name temp too high $temp C; "
                return 2
            fi
        fi
    done <<< "$(awk -F: '{if(NR<=3) print $1}' ${STAT_PATH}/smart.txt)"

    return 0
}

if [[ "$1" == "-h" ]] || [[ "$1" == "--help" ]]; then
    usage
    exit 0
fi

check_cmd smartctl
check_cmd lsscsi
check_cmd timeout
check_cmd stat

export CACHE_TIMEOUT=${1:-3600}

if [[ ! -f ${STAT_PATH}/lsscsi.log ]]; then
    lsscsi -gis 2>/dev/null | grep -E '35000|358ce' > ${STAT_PATH}/lsscsi.log
fi

if [[ $(wc -l < ${STAT_PATH}/lsscsi.log) -ge 1 ]]; then
    checkscsi_top "$CACHE_TIMEOUT"
    if [[ $? -eq 0 ]]; then
        echo "SCSI_TEMP:OK;"
        exit 0
    else
        echo "SCSI_TEMP:ERR;"
        exit 2
    fi
else
    echo "NO_JBOD;"
    exit 0
fi