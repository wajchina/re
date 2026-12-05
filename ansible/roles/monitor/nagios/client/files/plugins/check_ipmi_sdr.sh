#!/bin/bash
###########################################################################
# Script:       check_ipmi_sdr.sh
# Author:       Homer Li
# Date:         2026-04-03
# Description:  Check IPMI SDR
# Dependencies: ipmitool, stat, grep, awk
###########################################################################

check_cmd() {
    command -v "$1" >/dev/null 2>&1 || { echo "Please install $1"; exit 1; }
}

export TIME_NOW=$(date +%s)
export STAT_PATH="/dev/shm/nrpe_stat_3719497dd5a473e8"
mkdir -p "$STAT_PATH"

check_cmd ipmitool
check_cmd systemd-detect-virt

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
    return 2
}

check_ipmi() {

    if [[ "$(systemd-detect-virt)" != "none" ]]; then
        echo -n "vm, skip ipmi; "
        return 0
    fi

    local ipmi_cache="${STAT_PATH}/ipmi.txt"
    local sdrout=""
    local time_out="$1"
    if [[ ! $time_out =~ ^[0-9]+$ ]]; then
        time_out=21600
    fi

    if [[ ! -s "$ipmi_cache" ]] || ! grep -qEi 'Temp|Fan|CPU|MEM|PCI' "$ipmi_cache" 2>/dev/null; then
        sdrout=$(ipmitool sdr 2>/dev/null | grep -viE 'unspecified|disabled')
        echo "$sdrout" > "$ipmi_cache"
    fi

    if ! is_cache_valid "$ipmi_cache" $time_out; then
        sdrout=$(ipmitool sdr 2>/dev/null | grep -viE 'unspecified|disabled')
        if echo "$sdrout" > "$ipmi_cache"; then
            echo -n "cache valid, update sucessful;"
        else
            echo -n "$ipmi_cache cache valid, update failed;"
    	    return 2
        fi
    fi

    [[ -z "$sdrout" ]] && sdrout=$(cat "$ipmi_cache" 2>/dev/null)

    local fanout cpuout powerout memoryout envtempout
    fanout=$(echo "$sdrout" | grep -iE 'Fan')
    cpuout=$(echo "$sdrout" | grep -iE 'CPU|^Temp'| grep -v CPU_Tjmax)
    powerout=$(echo "$sdrout" | grep -iE 'PSU|PG Fail|PS[0-9]')
    memoryout=$(echo "$sdrout" | grep -iE 'Memory|DIMM')
    envtempout=$(echo "$sdrout" | grep -iE 'Ambient.*Temp|Inlet.*Temp|Peripheral.*Temp|Inlet.*Ambient')

    local fcode=0 ccode=0 pcode=0 mcode=0 ecode=0 nofan=0

    local ipmi_fan="${STAT_PATH}/ipmi_fan"
    if echo -n "$fanout" > "$ipmi_fan" && [[ $(wc -m < "$ipmi_fan") -gt 32 ]]; then
        if echo "$fanout" | grep -qi rpm; then
            local fan_count cached_count
            fan_count=$(echo "$fanout" | grep -ic rpm 2>/dev/null || echo 0)
            cached_count=$(grep -ic rpm "$ipmi_fan" 2>/dev/null || echo 0)
            if [[ $fan_count -ne $cached_count ]]; then
                echo -n "ipmi_fan:lost_fan_info; "
                fcode=2
            fi
        else
            ((nofan++))
        fi
    else
	echo -n "ipmi fanout no fan info;"
	rcode=2
    fi
    if echo $fanout | grep -Ei "Fans|Presence" > /dev/null
    then
      echo $fanout | grep -Ei "Fans|Presence" | awk '{if(tolower($NF)!="ok") {printf $1" fan_err:"$NF"; ";exit 2}}'
      if [[ $? -eq 2 ]]; then
        fcode=$?
      fi
    else
      ((nofan++))
    fi

    [[ $nofan -ge 2 ]] && { echo -n "ipmi_fan:no_fan_info; "; fcode=1; }

    if [[ $1 != "nopsu" ]]; then
        if echo "$powerout" | grep -qi "ok"; then
            if grep -qi supermicro /sys/devices/virtual/dmi/id/sys_vendor 2>/dev/null; then
                echo "$powerout" | awk -F'|' '{if(tolower($2)!~/0x01/) {gsub(/[ ]+/," ",$2);printf "ps_err:"$2; exit 2}}'
                pcode=$?
            else
                echo "$powerout" | awk '{a[$1]=$NF;if(tolower($NF)!="ok") {printf "ps_err:"$NF";";exit 2}}END {for (i in a) {printf i"_"toupper(a[i])";"}}'
                pcode=$?
            fi
        else
            echo -n " WARN:NOT_FOUND_PS_INFO; "
            pcode=1
        fi
    fi

    local ipmi_mem="${STAT_PATH}/ipmi_mem"
    echo -n "$memoryout" > "$ipmi_mem" 2>/dev/null

    if [[ -s "$ipmi_mem" ]] && { [[ $(echo "$memoryout" | wc -l) -ne $(wc -l < "$ipmi_mem") ]] || [[ $(wc -m < "$ipmi_mem") -gt 32 ]]; }; then
        local orgi_val now_val
        orgi_val=$(awk '{a[$NF]++} END{for(i in a) {if(tolower(i)=="ok") {sum+=a[i]} }; print sum+0}' "$ipmi_mem")
        now_val=$(echo "$memoryout" | awk '{a[$NF]++} END{for(i in a) {if(tolower(i)=="ok") {sum+=a[i]} }; print sum+0}')

        if [[ "$orgi_val" -ne "$now_val" ]]; then
            echo -n "mem_err:mismatch; "
	    cat "$ipmi_mem" > /tmp/mem_past.HSsXaSfs
            mcode=2
	else
           echo -n "DIMM_OK;"
        fi
    fi

    local cpu_temp env_temp
    cpu_temp=$(echo "$cpuout" | grep -i degrees)
    if [[ -n "$cpu_temp" ]]; then
        echo "$cpu_temp" | awk -F'|' '{print $2}' | awk 'BEGIN{c=1; rc=0}
        {sum+=$1; c++; if($1>=90) {printf "CPU:"$1" C temp too high; "; rc=2}}
        END{if(rc==0) {printf "CPU:%dC; ", sum/(c-1)} else {exit rc}}'
        ccode=$?
    else
        echo -n " temp_err:no_cpu_temp; "
        ccode=1
    fi

    env_temp=$(echo "$envtempout" | grep -i degrees)
    if [[ -n "$env_temp" ]]; then
        echo "$env_temp" | awk -F'|' '{print $2}' | awk 'BEGIN{c=1; rc=0}
        {sum+=$1; c++; if($1>50) {printf "Env temp: "$1" C temp too high; "; rc=2}}
        END{if(rc==0) {printf "ENV:%dC; ", sum/(c-1)} else {exit rc}}'
    else
        echo -n " temp_err:no_inlet_temp; "
        ecode=1
    fi

    if [[ $pcode -ge 2 ]] || [[ $ccode -ge 2 ]] || [[ $fcode -ge 2 ]] || [[ $mcode -ge 2 ]] || [[ $ecode -ge 2 ]] ||
       [[ $pcode -lt 0 ]] || [[ $ccode -lt 0 ]] || [[ $fcode -lt 0 ]] || [[ $mcode -lt 0 ]] || [[ $ecode -lt 0 ]]
    then
        return 2
    elif [[ $pcode -eq 1 ]] || [[ $ccode -eq 1 ]] || [[ $fcode -eq 1 ]] || [[ $mcode -eq 1 ]] || [[ $ecode -eq 1 ]]; then
        return 1
    fi

    return 0
}

if [[ "$1" == "-h" ]] || [[ "$1" == "--help" ]]; then
    echo "ver: 20260316"
    echo "Usage: $0 [nopsu]"
    echo "  nopsu: skip power supply check"
    exit 0
fi

check_ipmi "$1"
exit $?
