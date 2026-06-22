# Self-hosted RustDesk on Azure

One-shot Bicep deployment of a self-hosted [RustDesk](https://rustdesk.com/) server
(hbbs + hbbr) on a small Ubuntu 24.04 VM in Azure.

## What it deploys

- Resource group (created by `deploy.sh`)
- VNet (10.20.0.0/16) + subnet
- NSG with inbound rules: TCP 22, TCP 21115-21119, UDP 21116
- Standard public IP with DNS label → `<dnsPrefix>-<dnsOwner>.<region>.cloudapp.azure.com` (owner is optional)
- NIC
- Ubuntu 24.04 LTS VM (default `Standard_B1s`, ~$8/mo) with SSH-key auth
- `cloud-init` that installs Docker + Compose plugin, configures `ufw`, and
  launches the two RustDesk containers (`hbbs`, `hbbr`) with `network_mode: host`.
  The relay flag `-r <publicIp>:21117` is auto-filled from the VM's IMDS metadata.

## Prereqs

- Azure CLI logged in (`az login`)
- An SSH public key (`~/.ssh/id_ed25519.pub` or `~/.ssh/id_rsa.pub`)
- `jq` (optional, used by deploy.sh to pretty-print outputs)

## Deploy

```bash
./deploy.sh
```

Override defaults via env vars:

```bash
LOCATION=centralus RG_NAME=rg-rustdesk DNS_OWNER=ianphil \
VM_SIZE=Standard_B1s ./deploy.sh
```

Wait ~3-5 minutes after the deployment completes for cloud-init to finish
installing Docker and pulling the containers.

## Get the server key

```bash
ssh azureuser@<fqdn> "sudo docker logs hbbs 2>&1 | grep -i 'Key:'"
```

The exact command is printed in the deployment outputs as `getKeyCommand`.

## Configure the RustDesk client

Settings → Network → ID/Relay Server:

- **ID Server:** `<dnsPrefix>-<dnsOwner>.<region>.cloudapp.azure.com` (or the public IP)
- **Relay Server:** same
- **Key:** the value from the `hbbs` logs above

## Tear down

```bash
az group delete --name rg-rustdesk --yes --no-wait
```

## Notes

- Data (including the generated key) lives in `/opt/rustdesk/data` on the VM.
  Snapshot the OS disk or back up that directory if you want it durable.
- NSG rules are wide-open by source (`*`). If you have a known client IP range,
  tighten `sourceAddressPrefix` in `main.bicep`.
- This uses the OSS server. For web console / user management, see
  [RustDesk Server Pro](https://rustdesk.com/docs/en/self-host/rustdesk-server-pro/).
