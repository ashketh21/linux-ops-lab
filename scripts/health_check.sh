#!/usr/bin/env bash
# Daily Linux Operations Health Check Script
# Checks disk (>80% warning), memory/swap, failed systemd units, and container status.
# Usage: ./health_check.sh
# Cron example: 0 6 * * * /usr/local/bin/health_check.sh >> /var/log/sysops-health.log 2>&1

set -uo pipefail

DISK_WARN_THRESHOLD=80
HOSTNAME_SHORT="$(hostname -s 2>/dev/null || hostname)"
TIMESTAMP="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
WARNINGS=0

echo "================================================================="
echo "[$TIMESTAMP] HEALTH CHECK START — Host: $HOSTNAME_SHORT"
echo "================================================================="

# 1. Disk Usage Check
echo "--- Disk Utilization (Threshold: ${DISK_WARN_THRESHOLD}%) ---"
while IFS= read -r line; do
  usage_pct="$(echo "$line" | awk '{print $5}' | tr -d '%')"
  mount_pt="$(echo "$line" | awk '{print $6}')"
  echo "  $line"
  if [[ "$usage_pct" =~ ^[0-9]+$ ]] && (( usage_pct >= DISK_WARN_THRESHOLD )); then
    echo "  [WARN] Disk usage on $mount_pt is ${usage_pct}% (>= ${DISK_WARN_THRESHOLD}%)"
    ((WARNINGS++))
  fi
done < <(df -hP -x tmpfs -x devtmpfs -x overlay -x squashfs | tail -n +2)

# 2. Memory & Swap Summary
echo "--- Memory & Swap ---"
free -h | sed 's/^/  /'

# 3. Failed systemd Units
echo "--- Failed systemd Units ---"
failed_units="$(systemctl --failed --no-legend --no-pager 2>/dev/null || true)"
if [[ -n "$failed_units" ]]; then
  echo "$failed_units" | sed 's/^/  [WARN] /'
  ((WARNINGS++))
else
  echo "  OK: 0 failed systemd units"
fi

# 4. Container Runtime Status (Podman / Docker)
echo "--- Container Workloads ---"
runtime_found=0

if command -v podman >/dev/null 2>&1; then
  runtime_found=1
  echo "  [Podman]"
  podman ps -a --format "    {{.Names}} | {{.Status}} | {{.Ports}}" 2>/dev/null || echo "    (unable to query rootless podman for current user)"
  unhealthy_podman="$(podman ps -a --filter status=exited --filter status=dead --format '{{.Names}}' 2>/dev/null || true)"
  if [[ -n "$unhealthy_podman" ]]; then
    echo "  [WARN] Stopped/failed Podman containers: $unhealthy_podman"
    ((WARNINGS++))
  fi
fi

if command -v docker >/dev/null 2>&1; then
  runtime_found=1
  echo "  [Docker]"
  docker ps -a --format "    {{.Names}} | {{.Status}} | {{.Ports}}" 2>/dev/null || echo "    (unable to query docker daemon)"
  unhealthy_docker="$(docker ps -a --filter status=exited --filter status=dead --format '{{.Names}}' 2>/dev/null || true)"
  if [[ -n "$unhealthy_docker" ]]; then
    echo "  [WARN] Stopped/failed Docker containers: $unhealthy_docker"
    ((WARNINGS++))
  fi
fi

if (( runtime_found == 0 )); then
  echo "  (No container runtime installed on this host)"
fi

# 5. Summary
echo "--- Summary ---"
if (( WARNINGS > 0 )); then
  echo "[$TIMESTAMP] HEALTH CHECK STATUS: WARN ($WARNINGS warning(s) detected)"
  exit 1
else
  echo "[$TIMESTAMP] HEALTH CHECK STATUS: OK"
  exit 0
fi
