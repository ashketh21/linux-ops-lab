# Multi-Distro Linux Virtualization, Container & Monitoring Lab (`linux-ops-lab`)

A reproducible, enterprise-style Linux operations lab built on **VMware Workstation Pro** using two standalone Linux OS ISOs (**Rocky Linux 9 Minimal** and **Ubuntu Server 24.04 LTS** — no Vagrant required).

Demonstrates hands-on Linux Systems Administration across virtualization, multi-distro management, rootless & Docker containers, observability/alerting, and automated patching and runbooks.

---

## Lab Overview

| Hostname | IP Address (`VMnet1`) | Operating System | Role & Key Services |
| --- | --- | --- | --- |
| `app-rhel` | `192.168.56.10` | Rocky Linux 9 Minimal | Application host — Rootless Podman NGINX (`:8080`, systemd Quadlet + SELinux `:ro,Z`), `node_exporter` (`:9100`), `firewalld`, hardened SSH |
| `ops-ubuntu` | `192.168.56.11` | Ubuntu Server 24.04 LTS | Operations & monitoring host — Docker Compose (Prometheus `:9090`, Grafana `:3000`), Ansible Control Node, `node_exporter` (`:9100`), `ufw`, hardened SSH, daily health check |

### Key Capabilities Demonstrated

| Area | Implementation |
| --- | --- |
| Virtualization & Networking | VMware Workstation Pro with isolated Host-Only (`VMnet1`, `192.168.56.0/24`) + NAT (`VMnet8`) NICs and clean rollback snapshots |
| Multi-Distro Administration | Rocky Linux 9 (`dnf`, `firewalld`, SELinux) alongside Ubuntu 24.04 LTS (`apt`, `ufw`) |
| Containerized Workloads | Rootless Podman managed by `systemd` Quadlets + Docker Compose |
| Monitoring & Alerting | Prometheus + Grafana + `node_exporter`, `InstanceDown` & `HighCPUUsage` alert rules, scheduled Bash health checks with `logrotate` |
| Automation & Patching | Idempotent Ansible playbooks (`install_stack.yml`, `patch_systems.yml`) with safe cross-distro reboot detection |

---

## Repository Structure

```text
linux-ops-lab/
├── ansible/
│   ├── ansible.cfg                            # Default inventory, sysops user, sudo privilege escalation
│   ├── inventory.ini                          # [rhel] and [ubuntu] host groups
│   ├── install_stack.yml                      # Cross-distro baseline packages, node_exporter, firewall rules
│   └── patch_systems.yml                      # Cross-distro OS patching (dnf + apt) & reboot check
├── monitoring/
│   ├── docker-compose.yml                     # Prometheus + Grafana stack
│   ├── prometheus.yml                         # Scrape targets for app-rhel and ops-ubuntu
│   ├── alert_rules.yml                        # InstanceDown, HighCPUUsage, LowDiskSpace rules
│   └── grafana/provisioning/datasources/
│       └── prometheus.yml                     # Auto-provisioned Prometheus datasource
├── podman/
│   ├── app-index.html                         # Custom status page served by rootless Podman
│   └── web-status.container                   # Podman Quadlet systemd unit for reboot persistence
├── scripts/
│   ├── health_check.sh                        # Daily ops check (disk, RAM, failed units, containers)
│   └── sysops-health.logrotate                # Logrotate policy for /var/log/sysops-health.log
└── docs/
    ├── RUNBOOK.md                             # Daily ops, patching SOP, incident response, VMware rollback
    └── screenshots/
        └── grafana-cpu-stress.png             # Grafana Dashboard 1860 during stress test
```

---

## Quick Start Summary

1. **Provision VMs in VMware Workstation Pro**:
   - Configure `VMnet1` (Host-Only) to `192.168.56.0/24` with local DHCP disabled.
   - Create `app-rhel` (Rocky Linux 9 Minimal, `192.168.56.10/24`) and `ops-ubuntu` (Ubuntu Server 24.04 LTS, `192.168.56.11/24`), each with Adapter 1 = NAT and Adapter 2 = Host-Only (no gateway on Adapter 2).
   - Take baseline snapshot `01-clean-baseline` on both VMs.
2. **Harden SSH**:
   - Distribute ED25519 keys from the Windows host and from `ops-ubuntu` to both VMs.
   - Deploy `/etc/ssh/sshd_config.d/01-hardening.conf` (`PermitRootLogin no`, `PasswordAuthentication no`, `PubkeyAuthentication yes`), test with `sudo sshd -t`, and reload SSH.
3. **Run Ansible Baseline Stack (from `ops-ubuntu`)**:
   ```bash
   cd ~/linux-ops-lab/ansible
   ansible all -m ping
   ansible-playbook install_stack.yml
   ```
4. **Deploy Rootless Podman Quadlet (on `app-rhel`)**:
   ```bash
   sudo dnf install -y podman
   sudo loginctl enable-linger sysops
   mkdir -p ~/.config/containers/systemd
   cp ~/linux-ops-lab/podman/app-index.html ~/app-index.html
   cp ~/linux-ops-lab/podman/web-status.container ~/.config/containers/systemd/
   systemctl --user daemon-reload
   systemctl --user start web-status.service
   ```
   Verify at `http://192.168.56.10:8080`.
5. **Start Prometheus & Grafana (on `ops-ubuntu`)**:
   ```bash
   cd ~/linux-ops-lab/monitoring
   docker compose up -d
   ```
   - Prometheus targets: `http://192.168.56.11:9090/targets`
   - Prometheus alerts: `http://192.168.56.11:9090/alerts`
   - Grafana: `http://192.168.56.11:3000` (default login `admin` / `admin`; import Dashboard ID `1860`).
6. **Schedule Daily Health Check (both VMs)**:
   ```bash
   sudo cp ~/linux-ops-lab/scripts/health_check.sh /usr/local/bin/health_check.sh
   sudo chmod +x /usr/local/bin/health_check.sh
   sudo cp ~/linux-ops-lab/scripts/sysops-health.logrotate /etc/logrotate.d/sysops-health
   sudo touch /var/log/sysops-health.log && sudo chown sysops:sysops /var/log/sysops-health.log
   ```

---

## Live Monitoring & Incident Verification

Grafana **Node Exporter Full (Dashboard 1860)** monitoring `app-rhel` (`192.168.56.10:9100`), showing both the controlled `InstanceDown` service-stop gap and the 60-second `stress-ng --cpu 2 --timeout 60s` CPU spike (~99.5% utilization):

![Grafana CPU Stress Test and Incident Gap](docs/screenshots/grafana-cpu-stress.png)

---

## Operations Documentation

See [docs/RUNBOOK.md](docs/RUNBOOK.md) for daily checks, cross-distro patching SOP, incident response playbooks, and VMware snapshot rollback procedures.
