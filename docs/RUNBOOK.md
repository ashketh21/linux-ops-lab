# Linux Operations Runbook (`linux-ops-lab`)

Standard Operating Procedures (SOPs) for day-to-day administration, cross-distro patching, incident response, and hypervisor snapshot rollback across `app-rhel` (Rocky Linux 9) and `ops-ubuntu` (Ubuntu Server 24.04 LTS).

---

## 1. Environment Quick Reference

| Hostname | IP Address | OS | Key Services & Ports |
| --- | --- | --- | --- |
| `app-rhel` | `192.168.56.10` | Rocky Linux 9 Minimal | SSH (`22`), Rootless Podman NGINX (`8080`), `node_exporter` (`9100`) |
| `ops-ubuntu` | `192.168.56.11` | Ubuntu Server 24.04 LTS | SSH (`22`), Grafana (`3000`), Prometheus (`9090`), `node_exporter` (`9100`), Ansible |

---

## 2. Day-to-Day Operations Checks

### Automated Daily Health Check
The `health_check.sh` script runs on both VMs via cron and logs to `/var/log/sysops-health.log` (rotated weekly by `/etc/logrotate.d/sysops-health`).

Run manually on any host:
```bash
/usr/local/bin/health_check.sh
tail -n 40 /var/log/sysops-health.log
```

### Quick Live Checks (from `ops-ubuntu`)
```bash
# Verify Ansible SSH reachability across all hosts
cd ~/linux-ops-lab/ansible && ansible all -m ping

# Verify Podman web status page on app-rhel
curl -I http://192.168.56.10:8080

# Verify Prometheus scrape targets
curl -s http://192.168.56.11:9090/api/v1/targets | grep -E '"health"|"instance"'
```

---

## 3. Cross-Distro OS Patching SOP

1. **Pre-Patch Snapshot (Change Safety)**:
   Power off or quiesce VMs and take a pre-patch VMware snapshot from Windows PowerShell:
   ```powershell
   & "C:\Program Files\VMware\VMware Workstation\vmrun.exe" -T ws snapshot "<path-to-app-rhel.vmx>" pre-patch-YYYYMMDD
   & "C:\Program Files\VMware\VMware Workstation\vmrun.exe" -T ws snapshot "<path-to-ops-ubuntu.vmx>" pre-patch-YYYYMMDD
   ```
2. **Run Patching Playbook (from `ops-ubuntu`)**:
   ```bash
   cd ~/linux-ops-lab/ansible
   ansible-playbook patch_systems.yml
   ```
   - Upgrades Rocky Linux 9 via `dnf` and checks `needs-restarting -r`.
   - Upgrades Ubuntu 24.04 via `apt` and checks `/var/run/reboot-required`.
   - **Does not auto-reboot** — outputs a per-host `REBOOT REQUIRED = YES/NO` summary.
3. **Controlled Reboot (if required)**:
   Reboot one host at a time during the maintenance window:
   ```bash
   ssh sysops@192.168.56.10 "sudo reboot"
   ```
4. **Post-Reboot Verification**:
   - Confirm `http://192.168.56.10:8080` returns `200 OK` (Podman Quadlet auto-started).
   - Confirm both targets show `UP` at `http://192.168.56.11:9090/targets`.
   - Re-run `/usr/local/bin/health_check.sh` and verify `STATUS: OK`.

---

## 4. Incident Response Playbooks

### Incident A: `InstanceDown` Alert Fires
**Symptom**: Prometheus reports `InstanceDown` (`up == 0` for >30s) for `app-rhel:9100` or `ops-ubuntu:9100`.

1. Check network reachability from `ops-ubuntu`:
   ```bash
   ping -c 3 192.168.56.10
   ```
2. SSH to the affected host and inspect `node_exporter`:
   ```bash
   sudo systemctl status node_exporter
   sudo journalctl -u node_exporter -n 30 --no-pager
   ```
3. Verify firewall allows `9100/tcp` from `192.168.56.0/24`:
   - Rocky 9: `sudo firewall-cmd --list-all`
   - Ubuntu 24.04: `sudo ufw status verbose`
4. Restart the exporter and confirm recovery:
   ```bash
   sudo systemctl restart node_exporter
   curl -s http://localhost:9100/metrics | head -n 5
   ```
5. Verify the target returns to `UP` in Prometheus (`http://192.168.56.11:9090/targets`) and the alert clears.

### Incident B: `HighCPUUsage` Alert Fires
**Symptom**: CPU usage exceeds 80% for >30s.

1. SSH to the affected host and identify top CPU consumers:
   ```bash
   ps aux --sort=-%cpu | head -n 15
   htop
   ```
2. Check if a container workload is saturating CPU:
   - `app-rhel`: `podman stats --no-stream`
   - `ops-ubuntu`: `docker stats --no-stream`
3. Mitigate runaway process or scale resources, then confirm CPU drops in Grafana Dashboard `1860`.

### Incident C: `app-rhel` Web Status Page (`:8080`) Unreachable
1. SSH to `app-rhel` as `sysops` and check the rootless Podman Quadlet service:
   ```bash
   systemctl --user status web-status.service
   podman ps -a
   podman logs web-status --tail 30
   ```
2. Check SELinux denials if NGINX returns `403 Forbidden`:
   ```bash
   ls -Z ~/app-index.html
   sudo ausearch -m avc -ts recent
   ```
   *(Ensure the volume mount uses `:ro,Z` in `~/.config/containers/systemd/web-status.container`.)*
3. Restart service if needed:
   ```bash
   systemctl --user restart web-status.service
   ```

---

## 5. Hypervisor Snapshot Rollback (VMware Workstation Pro)

If an OS upgrade, firewall rule, or SSH configuration locks you out or breaks a guest, roll back cleanly to `01-clean-baseline` (or your latest `pre-patch-*` snapshot).

### Option A: VMware Workstation Pro UI
1. Select the affected VM (`app-rhel` or `ops-ubuntu`).
2. Go to **VM** → **Snapshot** → **Snapshot Manager**.
3. Select `01-clean-baseline` → click **Go To** → confirm rollback and power on.

### Option B: Windows PowerShell (`vmrun`)
```powershell
$vmrun = "C:\Program Files\VMware\VMware Workstation\vmrun.exe"

# List available snapshots
& $vmrun -T ws listSnapshots "<path-to-vm.vmx>"

# Revert to clean baseline and start the VM
& $vmrun -T ws revertToSnapshot "<path-to-vm.vmx>" 01-clean-baseline
& $vmrun -T ws start "<path-to-vm.vmx>"
```
