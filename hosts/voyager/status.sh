#!/usr/bin/env bash
# One-screen health summary of voyager, over SSH.
#
#   hosts/voyager/status.sh
set -euo pipefail

target=${VOYAGER_TARGET:-root@10.100.20.10}

ssh "$target" '
  export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  section() { printf "\n== %s\n" "$1"; }

  section "system"
  uptime
  failed=$(systemctl --failed --no-legend --plain | wc -l)
  echo "failed units: $failed"
  [ "$failed" -eq 0 ] || systemctl --failed --no-legend --plain

  section "services"
  for unit in blocky garage k3s; do
    printf "%-8s %s\n" "$unit" "$(systemctl is-active "$unit")"
  done

  section "pool"
  zpool status -x tank
  zpool list -H -o name,size,alloc,free,health tank
  zpool status tank | grep -E "scan:|scrub|resilver" | sed "s/^ *//"

  section "drives"
  for d in /dev/disk/by-id/ata-*; do
    case $d in *-part*) continue ;; esac
    health=$(smartctl -H "$d" | sed -n "s/.*result: //p")
    temp=$(smartctl -A "$d" | awk "/Temperature_Celsius/ {print \$10}")
    # The drive reports the percentage remaining. Show the percentage done,
    # which reads the way progress usually does.
    test=$(smartctl -c "$d" | grep -A1 "Self-test execution status" | tr -s " \t\n" " " | sed "s/.*status: *//; s/^([ 0-9]*) //" | cut -c1-70)
    left=$(printf "%s" "$test" | sed -n "s/.* \([0-9]*\)% of test remaining.*/\1/p")
    [ -z "$left" ] || test="self-test running, $((100 - left))% done"
    printf "%s  %s  %sC  %s\n" "${d##*_}" "$health" "$temp" "$test"
  done

  section "temperatures"
  sensors | grep -E "Tctl|Composite"

  section "memory"
  free -g | sed -n "1,2p"

  section "cluster"
  kubectl get nodes --no-headers 2>&1 | cut -c1-60
  bad=$(kubectl get pods -A --no-headers 2>/dev/null | grep -v -E "Running|Completed" || true)
  if [ -z "$bad" ]; then echo "all pods running"; else echo "$bad"; fi

  burnin=$(systemctl list-units --all --no-legend --plain "burnin-*" | cut -d" " -f1)
  if [ -n "$burnin" ]; then
    section "burn-in"
    for unit in $burnin; do
      printf "%s: %s\n" "$unit" "$(systemctl is-active "$unit" || true)"
      journalctl -u "$unit" --no-pager -o cat -n 2 | cut -c1-120
    done
  fi
'
