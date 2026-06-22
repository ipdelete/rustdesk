#!/usr/bin/env bash
set -euo pipefail

# Config (override via env vars)
LOCATION="${LOCATION:-centralus}"
RG_NAME="${RG_NAME:-rg-rustdesk}"
DNS_PREFIX="${DNS_PREFIX:-rustdesk}"
DNS_OWNER="${DNS_OWNER:-}"
VM_SIZE="${VM_SIZE:-Standard_B1s}"
ADMIN_USERNAME="${ADMIN_USERNAME:-azureuser}"
SSH_KEY_PATH="${SSH_KEY_PATH:-$HOME/.ssh/id_ed25519.pub}"

if [[ ! -f "$SSH_KEY_PATH" ]]; then
  SSH_KEY_PATH="$HOME/.ssh/id_rsa.pub"
fi

if [[ ! -f "$SSH_KEY_PATH" ]]; then
  echo "No SSH public key found. Set SSH_KEY_PATH or generate one: ssh-keygen -t ed25519" >&2
  exit 1
fi

SSH_KEY="$(cat "$SSH_KEY_PATH")"

echo ">>> Using:"
echo "    Resource group: $RG_NAME"
echo "    Location:       $LOCATION"
echo "    DNS label:     ${DNS_PREFIX}${DNS_OWNER:+-$DNS_OWNER}"
echo "    VM size:        $VM_SIZE"
echo "    Admin user:     $ADMIN_USERNAME"
echo "    SSH key:        $SSH_KEY_PATH"
echo

echo ">>> Creating resource group..."
az group create --name "$RG_NAME" --location "$LOCATION" --output none

echo ">>> Deploying Bicep template..."
az deployment group create \
  --resource-group "$RG_NAME" \
  --template-file "$(dirname "$0")/main.bicep" \
  --parameters \
      location="$LOCATION" \
      adminUsername="$ADMIN_USERNAME" \
      sshPublicKey="$SSH_KEY" \
      dnsPrefix="$DNS_PREFIX" \
      dnsOwner="$DNS_OWNER" \
      vmSize="$VM_SIZE" \
  --output json \
  --query 'properties.outputs' | tee /tmp/rustdesk-deploy.json

echo
echo ">>> Done. Outputs above. The VM is now installing Docker and starting hbbs/hbbr."
echo ">>> Give it ~3-5 minutes for cloud-init to finish before fetching the key:"
echo
jq -r '.getKeyCommand.value' /tmp/rustdesk-deploy.json 2>/dev/null || true
echo
echo ">>> Configure your RustDesk client with the FQDN as ID/Relay Server and the printed Key."
