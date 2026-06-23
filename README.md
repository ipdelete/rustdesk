# Self-hosted RustDesk on Azure (Tailscale-only)

One-shot Bicep deployment of a self-hosted [RustDesk](https://rustdesk.com/) server
(hbbs + hbbr) on a small Ubuntu 24.04 VM in Azure, accessible only via
[Tailscale](https://tailscale.com/).

The VM has **zero inbound exposure to the internet** — no public IP, no open
NSG rules. All traffic (SSH and RustDesk) flows over the Tailscale tunnel.

## What it deploys

- Resource group (created by `deploy.sh`)
- VNet (10.30.0.0/16) + subnet with NAT gateway (egress only)
- NSG with no inbound allow rules (default deny)
- NAT gateway + public IP for outbound traffic only
- NIC (no public IP)
- Ubuntu 24.04 LTS VM (default `Standard_B1s`, ~$8/mo)
- `cloud-init` that:
  - Installs Tailscale, joins the VM to your tailnet as `rustdesk-azure`
    with Tailscale SSH enabled
  - Configures `ufw` to deny all inbound except on the `tailscale0` interface
  - Installs Docker + Compose plugin
  - Launches the two RustDesk containers (`hbbs`, `hbbr`) with
    `network_mode: host`, relay address auto-filled from the Tailscale IP

## Prereqs

- Azure CLI logged in (`az login`)
- A [Tailscale](https://tailscale.com/) account with [MagicDNS](https://tailscale.com/kb/1081/magicdns/) enabled
- A Tailscale auth key (`tskey-auth-...`) — generate one at
  https://login.tailscale.com/admin/settings/keys with short expiry
- `jq` (optional, used by deploy.sh to pretty-print outputs)

## Deploy

```bash
./deploy.sh
```

You'll be prompted for a Tailscale auth key, or set it via env var:

```bash
TAILSCALE_AUTHKEY=tskey-auth-... ./deploy.sh
```

Override other defaults via env vars:

```bash
LOCATION=centralus RG_NAME=rg-rustdesk-private \
VM_SIZE=Standard_B1s ./deploy.sh
```

Wait ~3-5 minutes after the deployment completes for cloud-init to finish
installing Tailscale + Docker and pulling the containers.

## Get the server key

```bash
tailscale ssh azureuser@rustdesk-azure "sudo docker logs hbbs 2>&1 | grep -i 'Key:'"
```

The exact command is printed in the deployment outputs as `getKeyCommand`.

## Configure the RustDesk client

Settings → Network → ID/Relay Server:

- **ID Server:** `rustdesk-azure` (Tailscale MagicDNS) or the Tailscale IP
- **Relay Server:** same
- **Key:** the value from the `hbbs` logs above

The client machine must be on the same Tailscale tailnet.

## Security recommendations

- **Tailscale ACLs:** Restrict which devices on your tailnet can reach
  `rustdesk-azure`. See [Tailscale ACLs](https://tailscale.com/kb/1018/acls/).
- **Auth key expiry:** Use short-lived Tailscale auth keys. The key is only
  needed at first boot; the VM stays joined after the key expires.

## Tear down

```bash
az group delete --name rg-rustdesk-private --yes --no-wait
```

## Notes

- Data (including the generated key) lives in `/opt/rustdesk/data` on the VM.
  Snapshot the OS disk or back up that directory if you want it durable.
- This uses the OSS server. For web console / user management, see
  [RustDesk Server Pro](https://rustdesk.com/docs/en/self-host/rustdesk-server-pro/).
