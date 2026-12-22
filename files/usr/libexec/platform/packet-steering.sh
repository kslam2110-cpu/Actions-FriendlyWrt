#!/bin/sh
# NanoPi R76S A53 pure RPS steering hook:
#   eth0 rx-0 -> CPU1 (mask 02)
#   eth1 rx-0 -> CPU2 (mask 04)

[ "${1:-}" = "0" ] && exit 0

[ -w /sys/class/net/eth0/queues/rx-0/rps_cpus ] && echo 02 > /sys/class/net/eth0/queues/rx-0/rps_cpus
[ -w /sys/class/net/eth1/queues/rx-0/rps_cpus ] && echo 04 > /sys/class/net/eth1/queues/rx-0/rps_cpus

exit 0
