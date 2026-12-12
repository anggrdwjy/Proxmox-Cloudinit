## build-cloudinit — Ubuntu 26.04 Cloud-Init Template for Proxmox VE

Build a reusable Ubuntu 26.04 Cloud-Init template on Proxmox VE, then clone it fast with automatic VMID, IP address, and VM name assignment.

Designed for lab / homelab use: one template, many identical VMs, no manual IP bookkeeping.


## What This Repo Does

| Step | Script | Result |
| --- | --- | --- |
| 1 | `download-ubuntu2604.sh` | Downloads the official Ubuntu 26.04 cloud image + `SHA256SUMS` and verifies checksum |
| 2 | `build-ubuntu2604.sh` | Creates a Cloud-Init VM from that image (CPU, RAM, disk, network, user, network config) |
| 3 | `clone-ubuntu2604.sh` | Clones the template with the next free VMID and the next free IP in `10.13.4.0/24` |


## Requirements

### Proxmox Host

- Proxmox VE (tested on PVE 8 / 9)
- Storage `local` available for VM disks and Cloud-Init drive
- Bridge `vmbr0` exists
- VLAN `13` available on `vmbr0` (template uses `tag=13`)
- Enough space: template disk is resized to `50G`
- SSH access to Proxmox host as `root` (or a user with `VM.Allocate`, `VM.Clone`, `VM.Config.*` privileges)

### Network / Router / Firewall

Before running `build-ubuntu2604.sh`, prepare this on your router / gateway:

1. Reserve / allow the template IP statically: `10.13.4.1/24`
2. Reserve the clone pool: `10.13.4.11` – `10.13.4.250`
3. Gateway: `10.13.4.254`
4. Allow outbound traffic from those IPs for:
   - DNS (`1.1.1.1` / `8.8.8.8` or your local DNS)
   - HTTP / HTTPS (for `apt update` and cloud-image download)
   - SSH (TCP `22`) if you access VMs from outside the subnet
5. If the router has a firewall, allow the template IP and clone pool explicitly. A VM that cannot reach the gateway will look like “no internet” even if Cloud-Init succeeded.

### Local Machine

- `git`
- SSH client (`ssh`, or PuTTY on Windows)
- Optional: `ssh-keygen` / PuTTYgen if you use SSH key login

## Repository Structure

```text
build-cloudinit/
├── download-ubuntu2604.sh   # Download + verify Ubuntu 26.04 cloud image
├── build-ubuntu2604.sh      # Build Cloud-Init template VM
├── clone-ubuntu2604.sh       # Clone template with auto VMID + auto IP
└── README.md
```

## Quick Start

```bash
# 1. Clone this repo (on the Proxmox host, or on a machine that can SSH to it)
git clone https://github.com/user/build-cloudinit.git
cd build-cloudinit

# 2. Download the image
bash download-ubuntu2604.sh

# 3. Build the template
bash build-ubuntu2604.sh

# 4. Clone a new VM (auto IP + auto VMID)
bash clone-ubuntu2604.sh

# Clone with a specific IP (must be free in 10.13.4.0/24)
bash clone-ubuntu2604.sh 10.13.4.50
```

## Step 1 — Clone the Repository

```bash
git clone https://github.com/anggrdwjy/Proxmox-Cloudinit.git
cd Proxmox-Cloudinit
```

## Step 2 — Download Ubuntu 26.04 Cloud Image

```bash
bash download-ubuntu2604.sh
```

What it does:

1. Changes directory to `/var/lib/vz/template/iso/`
2. Downloads:
   - `ubuntu-26.04-server-cloudimg-amd64.img`
   - `SHA256SUMS`
3. Verifies integrity:
   ```bash
   sha256sum --check --ignore-missing SHA256SUMS
   ```

Verify manually:

```bash
ls -lh /var/lib/vz/template/iso/ubuntu-26.04-server-cloudimg-amd64.img
ls -lh /var/lib/vz/template/iso/SHA256SUMS
```

Expected: checksum check returns `OK`. If it fails, delete the `.img` file and re-download — do not build a template from a corrupt image.

```bash
# Quick workaround until the path is unified:
cp /var/lib/vz/template/iso/ubuntu-26.04-server-cloudimg-amd64.img /tmp/
```

## Step 3 — Build the Cloud-Init Template

### Before you run it

1. Make sure the template IP `10.13.4.1/24` is already reserved / allowed on the router gateway and firewall (see [Requirements](#requirements)).
2. Make sure no VM is using the template VMID (see [Configuration](#configuration)).
3. Decide your login method:
   - Password login (quick for lab), **or**
   - SSH key login (recommended, see [SSH Key Login](#ssh-key-login))

### Run

```bash
bash build-ubuntu2604.sh
```

### What the script creates

| Setting | Value in current script |
| --- | --- |
| Template VMID | `30000` |
| VM name | `cloudinit-ubuntu2604` |
| Memory | `8192` MB (8 GB) |
| CPU cores | `4` |
| Network | `virtio`, bridge `vmbr0`, `firewall=1`, VLAN tag `13` |
| Disk controller | `virtio-scsi-pci` |
| Disk | `scsi0`, resized to `50G` |
| Cloud-Init drive | `ide2` (`local:cloudinit`) |
| Boot order | `scsi0` |
| QEMU Guest Agent | `enabled=1` |
| Cloud-Init IP | `10.13.4.1/24`, gateway `10.13.4.254` |
| Cloud-Init user | `ubuntu` |
| Nameserver | `1.1.1.1` |
| Search domain | `1.1.1.1` (see note below) |

After the script finishes, verify:

```bash
qm config 30000 | grep -E "net0|scsi0|ide2|ciuser|ipconfig"
qm status 30000
```

### Convert to template

Uncomment it, or run manually after verifying the config:

```bash
qm template 30000
```

Do not start the template VM and log in before converting it — booting it will bake machine-specific state (SSH host keys, machine-id) into every clone.

### Recommended hardening before converting to template

- Change the default `cipassword` in the script. Do not commit a real password to GitHub. Use a prompt / environment variable, or set it once after cloning:
  ```bash
  # Example: do not hardcode secrets in the repo
  qm set <VMID> --cipassword 'YOUR-STRONG-PASSWORD'
  ```
- Fix `searchdomain`: it should be a DNS domain (e.g. `lab.local`, `home.arpa`), not an IP address. `1.1.1.1` as a search domain will break DNS suffix search on clones.
  ```bash
  qm set 30000 --searchdomain lab.local
  # or remove it if you do not use a local domain
  ```
- If you use SSH keys, add the key at template or clone time (see below) instead of relying only on password login.


## Step 4 — Clone From the Template

```bash
# Auto: next free VMID + next free IP
bash clone-ubuntu2604.sh

# Manual IP:
bash clone-ubuntu2604.sh 10.13.4.50
```

### What the script does

1. Picks the next free VMID via `pvesh get /cluster/nextid`, minimum `30001`, skipping IDs already in use.
2. Picks the next free IP in `10.13.4.11` – `10.13.4.250` by scanning existing VM configs and names.
3. Generates a VM name from the IP: `srv-10-13-4-XX` (see naming note below).
4. Full clones the template: `qm clone <TEMPLATE_ID> <NEWID> --name <VM_NAME> --full 1`
5. Sets `ipconfig0` to `ip=<VM_IP>/24,gw=10.13.4.254`
6. Starts the VM and prints:
   ```text
   VM <NEWID> start, login: ssh ubuntu@<VM_IP>
   ```

### Configuration (clone script)

| Variable | Current value | Meaning |
| --- | --- | --- |
| `TEMPLATE_ID` | `30000` | Template to clone from |
| `SUBNET_BASE` | `10.13.4` | Clone subnet |
| `GATEWAY` | `10.13.4.254` | Default gateway for clones |
| `START_OCTET` | `11` | First usable clone IP |
| `END_OCTET` | `250` | Last usable clone IP |

> **Naming note:** `get_next_ip()` checks for existing names with prefix `labstack-`, but `clone_vm()` creates names with prefix `srv-`. That means the name-collision check never matches the names this script actually creates. Unify the prefix — either both `labstack-` or both `srv-` — so duplicate detection works. Suggested format (dash-only, no dots):
> ```text
> srv-10-13-4-50
> ```

### Verify a clone

```bash
qm status <NEWID>
qm config <NEWID> | grep -E "name|ipconfig|net0"
ping -c 3 <VM_IP>
ssh ubuntu@<VM_IP>
```

Wait 20–60 seconds after `qm start` for Cloud-Init to apply IP, user, and SSH config on first boot.


## SSH Key Login

Password login is fine for a quick lab, but SSH key login is more reliable and avoids `PasswordAuthentication` issues.

### Option A — Add key at clone time (recommended)

After cloning, before first SSH:

```bash
# On your local machine, if you do not have a key yet:
ssh-keygen -t ed25519 -C "ubuntu@proxmox"

# Copy it to the new VM (replace IP):
ssh-copy-id -i ~/.ssh/id_ed25519.pub ubuntu@10.13.4.50
```

Or set it via Proxmox Cloud-Init:

```bash
qm set <VMID> --sshkey ~/.ssh/id_ed25519.pub
qm reboot <VMID>
```

### Option B — Add key on the template

If every clone should share the same admin key:

```bash
qm set 30000 --sshkey ~/.ssh/id_ed25519.pub
```

Then re-clone. Existing clones will not inherit a key added later to the template.

### If key login fails

1. Check the key was actually applied: `qm config <VMID> | grep sshkey`
2. Check permissions inside the VM:
   ```bash
   ls -ld ~/.ssh ~/.ssh/authorized_keys
   # Should be: .ssh 700, authorized_keys 600, owned by ubuntu
   ```
3. Regenerate the key if it was created with an incompatible format. On Windows, use PuTTYgen → **Conversions → Export OpenSSH key**, or use `ssh-keygen` from Git Bash / WSL instead of exporting a `.ppk` directly.
4. If you are locked out, use Proxmox Console (**VM → Console**) to log in locally and fix `~/.ssh/authorized_keys`.


## Run From Another VM

If the scripts run on a different VM than the Proxmox host (not on Proxmox itself), `qm` / `pvesh` will not exist locally. Use one of these patterns:

### Option 1 — SSH to Proxmox (simplest, recommended)

```bash
# From your management VM:
ssh root@<PROXMOX_IP> 'bash -s' < clone-ubuntu2604.sh
```

Or copy the repo to Proxmox first, then run it there:

```bash
scp -r build-cloudinit root@<PROXMOX_IP>:/root/
ssh root@<PROXMOX_IP> "cd /root/build-cloudinit && bash clone-ubuntu2604.sh"
```

### Option 2 — SSH key auth (no password prompt)

```bash
# One-time: copy your key to Proxmox
ssh-copy-id root@<PROXMOX_IP>

# Then run without password:
ssh root@<PROXMOX_IP> "cd /root/build-cloudinit && bash clone-ubuntu2604.sh"
```

### Option 3 — SSH password auth (if key is not set up)

Use `sshpass` only on a trusted lab network, never commit the password:

```bash
sshpass -p 'YOUR-PROXMOX-PASSWORD' ssh root@<PROXMOX_IP> "bash /root/build-cloudinit/clone-ubuntu2604.sh"
```

> Do not store the Proxmox root password in the script or in Git. Prefer SSH keys.


## Configuration

All tunable values live at the top of each script. Change them there, not by editing `qm` commands inline.

### `build-ubuntu2604.sh`

| Variable / Setting | Change when... |
| --- | --- |
| `TEMPLATE_ID` | You need a different template ID (must match `clone-ubuntu2604.sh`) |
| `--memory`, `--cores` | VM needs more / less resources |
| `--net0 ... tag=13` | VLAN or bridge changes |
| `import-from=` | Image path changes |
| `qm disk resize ... 50G` | Template disk size changes |
| `--ipconfig0` | Template IP / gateway changes |
| `--ciuser`, `--cipassword` | Login user / password changes |
| `--nameserver`, `--searchdomain` | DNS changes |

### `clone-ubuntu2604.sh`

| Variable | Change when... |
| --- | --- |
| `TEMPLATE_ID` | Template ID changes |
| `SUBNET_BASE`, `GATEWAY` | Subnet moves |
| `START_OCTET`, `END_OCTET` | Clone pool grows / shrinks |


## Troubleshooting

### 1. Cannot log in to a cloned VM

- Check the credentials used at template build time (`ciuser` / `cipassword`).
- Try Proxmox Console first: **VM → Console**. If console login works but SSH fails, the problem is SSH / network, not the password.
- Alternative: load an SSH public key on the new clone (see [SSH Key Login](#ssh-key-login)):
  ```bash
  qm set <VMID> --sshkey ~/.ssh/id_ed25519.pub
  qm reboot <VMID>
  ```
- If Cloud-Init did not apply the user at all, check:
  ```bash
  qm config <VMID> | grep -E "ciuser|cipassword|ipconfig"
  cat /var/log/cloud-init.log  # inside the VM, via Console
  ```

### 2. SSH fails / `Permission denied (publickey)` / cannot SSH to Cloud-Init VM

Cloud-Init on Ubuntu 26.04 often disables password auth by default:

```bash
# Inside the VM via Proxmox Console:
cat /etc/ssh/sshd_config.d/60-cloud-init.conf
```

If it contains:

```text
PasswordAuthentication no
```

Change it to:

```text
PasswordAuthentication yes
```

Then restart SSH:

```bash
sudo systemctl restart ssh
# or
sudo systemctl restart sshd
```

Permanent fix (so future clones do not need manual editing):

- Set it on the template before converting to template, **or**
- Add a Cloud-Init snippet / `runcmd` that writes `PasswordAuthentication yes` on first boot, **or**
- Use SSH keys only and keep `PasswordAuthentication no` (more secure).

Also check the main config does not override it:

```bash
grep -R "PasswordAuthentication" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/
```

### 3. SSH public key login still fails

- Regenerate the key with a standard tool:
  - Linux / macOS: `ssh-keygen -t ed25519`
  - Windows: PuTTYgen → generate → **Conversions → Export OpenSSH key** (do not use the `.ppk` file directly for OpenSSH)
- Verify the key format starts with `ssh-ed25519` or `ssh-rsa`, single line, no line breaks.
- Verify the VM has the key:
  ```bash
  qm config <VMID> | grep sshkey
  cat ~/.ssh/authorized_keys  # inside VM
  ```
- Fix permissions inside the VM:
  ```bash
  chmod 700 ~/.ssh
  chmod 600 ~/.ssh/authorized_keys
  chown -R ubuntu:ubuntu ~/.ssh
  ```
- Check SSH logs inside the VM:
  ```bash
  sudo journalctl -u ssh --no-pager | tail -n 50
  ```

### 4. No internet on cloned VM

Check in this order:

**a) Inside the VM**

```bash
ip a
ip route
cat /etc/resolv.conf
cat /etc/netplan/*.yaml
ping -c 3 10.13.4.254
ping -c 3 1.1.1.1
ping -c 3 cloud-images.ubuntu.com
```

- If `ip a` shows no IP: Cloud-Init did not apply `ipconfig0`. Check `qm config <VMID>` and `cloud-init status`.
- If gateway ping fails: VLAN / bridge / firewall issue.
- If `1.1.1.1` ping works but domain ping fails: DNS issue → check `nameserver` and `searchdomain`.

**b) DNS / search domain**

```bash
# Inside VM:
cat /etc/resolv.conf
# Should show: nameserver 1.1.1.1 (or your DNS)
# Search domain should be a domain, not an IP
```

Fix on Proxmox:

```bash
qm set <VMID> --nameserver 1.1.1.1
qm set <VMID> --searchdomain lab.local
qm reboot <VMID>
```

**c) Router / firewall**

- Is the clone IP allowed on the gateway firewall?
- Is the clone IP in the allowed pool (`10.13.4.11–250`)?
- Is NAT / outbound allowed for that subnet?
- Is VLAN 13 tagged correctly on the Proxmox bridge and switch port?

### 5. VM is broken / error / stuck

Use Proxmox **Reset** first — it restarts the VM without wiping Cloud-Init config:

- Proxmox UI: **VM → Reset**, or:
  ```bash
  qm reset <VMID>
  ```

After reset, the VM should come back to its default Cloud-Init state. If it still fails:

```bash
qm status <VMID>
qm config <VMID>
journalctl -u pveproxy --no-pager | tail -n 100  # on Proxmox host
```

If the disk is corrupted or Cloud-Init is wedged, delete and re-clone — clones are cheap, templates are the source of truth:

```bash
qm stop <VMID>
qm destroy <VMID>
bash clone-ubuntu2604.sh
```

### 6. `qm clone` fails: template not found

- Check the template actually exists and is a template:
  ```bash
  qm list
  qm config 30000
  ```
- If you see a regular VM but not a template, run `qm template <ID>` first.
- If the ID does not exist, you have the ID mismatch from [Known Issues](#known-issues--fix-before-first-run) — align `TEMPLATE_ID` in both scripts.

### 7. `No empty IP in subnet`

- The pool `10.13.4.11–250` is full, or the scan is picking up stale IPs from deleted VMs.
- Free an IP by destroying an unused VM, or expand `END_OCTET` / change `SUBNET_BASE`.
- List used IPs:
  ```bash
  for vmid in $(qm list | awk 'NR>1 {print $1}'); do
    echo -n "$vmid: "; qm config $vmid 2>/dev/null | grep ipconfig0
  done
  ```

### 8. Checksum fails on download

```bash
rm /var/lib/vz/template/iso/ubuntu-26.04-server-cloudimg-amd64.img
bash download-ubuntu2604.sh
```

Do not skip the checksum. A truncated image will build a template that boots but fails randomly.

## Security Notes

- **Do not commit real passwords** to GitHub. The current `build-ubuntu2604.sh` contains a plaintext `cipassword`. Rotate it and move it to an env var / prompt / secret store before pushing to a public repo.
- Prefer SSH key login over password login for any VM exposed beyond the lab.
- Keep `PasswordAuthentication no` on production-like VMs. Enable `yes` only for lab debugging.
- Restrict Proxmox SSH to trusted IPs / VPN if the host is reachable from outside the lab.
- Keep the Proxmox host and template image updated: re-download the cloud image periodically and rebuild the template.

## Known Issues / Fix Before First Run

These are inconsistencies in the current scripts — fix them once, then the flow in this README works end-to-end:

1. **Image path mismatch**
   - `download-ubuntu2604.sh` → `/var/lib/vz/template/iso/`
   - `build-ubuntu2604.sh` → `/tmp/ubuntu-26.04-server-cloudimg-amd64.img`
   - Fix: use one path in both scripts.

2. **Template ID mismatch**
   - `build-ubuntu2604.sh` → `TEMPLATE_ID=40000`
   - `clone-ubuntu2604.sh` → `TEMPLATE_ID=30000`
   - Fix: use one ID in both scripts.

3. **Template conversion is disabled**
   - `build-ubuntu2604.sh` has `#qm template $VMID` commented out.
   - Fix: uncomment it after verifying config, or run `qm template <ID>` manually.

4. **`searchdomain` is an IP**
   - Current: `--searchdomain 1.1.1.1`
   - Fix: use a domain like `lab.local`, or omit it.

5. **VM name prefix mismatch in clone script**
   - `get_next_ip()` checks `labstack-*`, `clone_vm()` creates `srv-*`.
   - Fix: use one prefix in both functions.

6. **Hardcoded password**
   - Current: `--cipassword 'baseball123'` in `build-ubuntu2604.sh`.
   - Fix: prompt for it, read from env var, or use SSH keys only.


## Support

- [:octocat: Follow me on GitHub](https://github.com/anggrdwjy)
- [🔔 Subscribe me on Youtube](https://www.youtube.com/@anggarda.wijaya)

## Bug Report

Please open an issue on GitHub with as much information as possible if you found a bug.

- All the logs and message outputted
- etc

## License

This project is licensed under the **MIT License** — it is free to use, modify, and distribute, including for commercial purposes, as long as you include the copyright notice and this license.

See the full file at [`LICENSE`](LICENSE).
