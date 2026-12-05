#!/bin/bash
###########################################################################
# Script:       check_cpu_temp.sh
# Author:       Homer Li
# Date:         2026-03-16
# Description:  Check CPU temperature from thermal zones
# Dependencies: /sys class files, awk
###########################################################################

usage() {
    echo "ver: 20260316"
    echo "Usage: $0 [threshold]"
    echo "  threshold: Temperature threshold in Celsius (default: 85)"
    echo "  Examples: $0 85"
}

export CPU_TEMP_THRESHOLD=${1:-85}
if [[ $1 == "-h" ]] || [[ $1 == "--help" ]]; then
   usage
   exit 0
fi


if [[ ! "$CPU_TEMP_THRESHOLD" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
    echo "Error: Invalid temperature threshold: $CPU_TEMP_THRESHOLD"
    exit 2
fi

check_cpu_temp() {
    local temp_file="$1"
    local temp
    temp=$(cat "$temp_file" 2>/dev/null) && {
        printf "CPU:%sC; " "$(echo "$temp / 1000" | bc)"
        local celsius
        celsius=$(echo "$temp / 1000" | bc)
        [[ $(echo "$celsius > $CPU_TEMP_THRESHOLD" | bc) -eq 1 ]] && {
            echo -n " bad_cpu_temperature; "
            return 2
        }
    }
    return 0
}


for temp_path in /sys/class/hwmon/hwmon1/temp1_input \
                 /sys/class/hwmon/hwmon0/temp1_input \
                 /sys/class/thermal/thermal_zone0/temp; do
    if [[ -f "$temp_path" ]]; then
        check_cpu_temp "$temp_path"
        exit $?
    fi
done

echo -n " not get the cpu temp; "
exit 1
