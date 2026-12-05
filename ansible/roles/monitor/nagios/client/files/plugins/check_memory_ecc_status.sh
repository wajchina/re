#!/bin/bash
###########################################################################
# Script:       check_memory_ecc_status.sh
# Author:       Homer Li
# Date:         2026-03-16
# Description:  Check memory ECC status
# Dependencies: grep, awk
###########################################################################

usage() {
    echo "ver: 20260316"
    echo "Usage: $0 [-h|--help]"
    echo ""
    echo "Eg: $0 21600"
    echo "Update cache after 21600 seconds, first parameter range: 0-172800 second"
    echo ""
    echo "Description: Check memory ECC status on the system."
    echo "Exit Codes:"
    echo "  0 - Memory ECC is OK"
    echo "  1 - Warning: Memory ECC is deactivated but system is compatible"
    echo "  2 - Critical: Memory ECC error detected or deactivated"
}

check_ecc_status() {
    if [[ ! -f /sys/devices/system/edac/mc/mc0/ce_count ]]; then
        local kernel_major
        kernel_major=$(uname -r | cut -d. -f1)
        local kernel_patch
        kernel_patch=$(uname -r | cut -d. -f3 | cut -d- -f2)

        if [[ $kernel_major -lt 4 ]] && { [[ $kernel_patch -lt 1602 ]] && grep -qE '4314' /proc/cpuinfo; } || \
           { [[ $kernel_major -lt 4 ]] && grep -qE 'E-2136' /proc/cpuinfo; }; then
            echo -n " os deactive mem ecc,upgrade; "
            return 1
        else
            echo -n " err:os deactive mem ecc; "
            return 2
        fi
    fi
    cache_file="${STAT_PATH}/ce_count.txt"
    is_cache_valid "$cache_file" "$max_age"
    rcode=$?
    if [[ $rcode -eq 1 ]]; then
        cat /sys/devices/system/edac/mc/mc*/*e_count > "$cache_file"
    fi

    if [[ ! -s "$cache_file" ]]; then
      echo -n " ce_count data collection failed; "
      exit 2
    fi


    local error_count
    error_count=$(awk '$1 > 0 {print $1; exit}' $cache_file 2>/dev/null)

    if [[ -n "$error_count" ]] && [[ "$error_count" -gt 0 ]]; then
        echo -n " mem_ecc_err; "
        return 2
    fi

    echo -n " MECC:OK; "
    return 0
}

is_cache_valid() {
    local cache_file="$1"
    if [[ -s "$cache_file" ]]; then
        local stat_time
        stat_time=$(stat -c%Y "$cache_file" 2>/dev/null)
        if [[ -n "$stat_time" ]]; then
            local diff=$(($(date +%s) - stat_time))
            [[ $diff -le $max_age ]] && return 0
        fi
    fi
    return 1
}


# Check for help options
if [[ $1 == "-h" ]] || [[ $1 == "--help" ]]; then
  usage
  exit 0
fi

max_age="$1"
if [[ "$max_age" =~ ^[0-9]+$ ]] ;then
    if [[ "$max_age" -lt 0 ]] || [[ "$max_age" -gt 172800 ]]; then
        max_age=21600
    fi
else
    max_age=21600
fi

export STAT_PATH="/dev/shm/nrpe_stat_3719497dd5a473e8"
[[ ! -d "$STAT_PATH" ]] && mkdir -p "$STAT_PATH"

check_ecc_status
exit $?
