#!/bin/bash
###########################################################################
# Script:       check_system_log_errors.sh
# Author:       Homer Li
# Date:         2026-05-09
# Description:  Check system log errors
# Dependencies: date, uname, grep, gawk, dmesg, journalctl
# 2026-05-09: Fix #5
# 2026-06-18: Ref: !19
###########################################################################

set -o pipefail
        #if (match($0, /\<(e(th|n[sopx]|m)[[:alnum:]]+)\>[^"={}]*\<link\>[^"={}]*\<(up|down)\>/, m)) n[m[1]]++
#Within 24 hours
check_today() {
    journalctl --since yesterday _TRANSPORT=kernel _TRANSPORT=syslog _TRANSPORT=journal _TRANSPORT=stdout --no-pager 2>&1 | gawk 'BEGIN {rcode=0;IGNORECASE=1} /audit/ && !/lustre/ { next } /history\[[0-9]+\]:|cali[0-9a-f]{11}:/ { next } {
        if ($0 ~ /You are currently not seeing messages from other users and the system/) a["not_admin"]=20
        if ($0 ~ /temperature above threshold/ || $0 ~ /cpu clock throttled/) a["cpu_high_temp_err"]++
        if ($0 ~ /page allocation failure/ || $0 ~ /buffer errors/) a["page_err"]++
        if (match($0, /\<(e(th|n[sopx]|m)[[:alnum:]]+)\>[^"={}]*\<link\>[^"={}]*\<(up|down)\>/, m)) n[m[1]]++
        if ($0 ~ /definitely down/) a["nic_err"]++
        if ($0 ~ /smartd.*failure/) a["smart_err"]++
        if ($0 ~ /I\/O error/ || $0 ~ /Medium.*Error/ || $0 ~ /attempting task abort/) a["medium_err"]++
    } END {
        for (i in a) {
             if (a[i]>10) {
             printf i";"
             rcode=2
         }
        }
        for (i in n) {
             if (n[i]>10) {
                 printf i" link up/down "n[i];
                 rcode=2
             }
    }
    exit rcode
    }'
    local rcode=$?
    if [[ "$rcode" -eq 0 ]]; then
        echo -n "TODAY_LOG:OK;"
    fi
    return $rcode
}

#All messages
check_msg() {
    #journalctl --since "4 weeks ago" --no-pager 2>&1 | gawk 'BEGIN {rcode=0;IGNORECASE=1} {
    #"dmesg" is used for quick checks of the current kernel ring buffer.
    #Once a critical event is resolved, an administrator can run dmesg -C to clear the buffer
    #However, for a complete and persistent history of kernel messages, use journalctl -k
    dmesg 2>&1 | gawk 'BEGIN {rcode=0;IGNORECASE=1} {
        if ($0 ~ /Unrecovered/ || $0 ~ /attempting host reset/ || $0 ~ /mpt.*sas_cm.*Command Timeout/ ||  \
    $0 ~ /Failing path/ || $0 ~ /Synchronize Cache.*failed/ || $0 ~ /fault_state/) a["io_err"]++
        if ($0 ~ /replace the battery/ || $0 ~ /Battery has failed/) a["megaraid_err"]++
        if ($0 ~ /pcie.*error/) a["pci_err"]++
        if ($0 ~ /suspended/ || $0 ~ /zio.*err/) a["zfs_err"]++
        if ($0 ~ /Got.*BUG/ || $0 ~ /watchdog.*BUG/) b["kernel_err"]++
        if ($0 ~ /err.*bit ECC/ || $0 ~ /EDAC MC.*.[CU]E.*.csrow/) a["ecc_err"]++
        if ($0 ~ /unhealthy/ || $0 ~ /inactive.*second/ || $0 ~ /dirty page discard/ || $0 ~ /was unreachable/ ||  \
    $0 ~ /that node may be down/ || $0 ~ /peer.*has no available nets/ || $0 ~ /peer NI.*.recovery failed with/ ||  \
    $0 ~ /Failed to write/ || $0 ~ /may get corrupted/) b["lustre_err"]++
    if ($0 ~ "nvme.*(controller is down|reset.*controller|" \
         "connectivity lost|fail.*controller|" \
         "controller.*fail|I/O.*timeout|" \
         "timeout.*(reset|disable|draining)|" \
         "Abort status)")
    a["nvme_err"]++
        if ($0 ~ /not happen.*Data will be lost/ || $0 ~ /EXT4-fs[[:space:]]+error/ || \
    $0 ~ /bitmap error/ || $0 ~ /ldiskfs read-only/ || $0 ~ /filesystem read-only/) a["ext4_err"]++
        if ($0 ~ /not undergone testing/ || $0 ~ /not be certified/) a["cpu_warn"]++
    }
    END {
        for (i in a) {
             if (a[i]>0) {
             printf i";"
             rcode=2
         }
    }
        for (i in n) {
             if (n[i]>10) {
             printf i";"
             rcode=2
         }
    }
        exit rcode
    }'
    local rcode=$?
    if [[ "$rcode" -eq 0 ]]; then
        echo -n "ALL_MSG:OK;"
    fi
    return $rcode
}

rcode=0
gawk -v nproc=$(nproc) '{if(nproc<33) {load=200} else {load=nproc*8} ; if($1>load) {printf "Overload %d;",$1; exit 2}}' /proc/loadavg || rcode=2
check_msg || rcode=2
check_today || rcode=2

if [ $rcode -ne 0 ]; then
    exit 2
fi
