#!/usr/bin/env bash
set -euo pipefail

LOCATION="${LOCATION:-centralus}"
RG_NAME="${RG_NAME:-rg-rustdesk-private}"
VM_SIZE="${VM_SIZE:-Standard_B1s}"
ADMIN_USERNAME="${ADMIN_USERNAME:-azureuser}"

# Azure requires an SSH key in the Linux profile even though port 22 is blocked
# by the NSG and ufw. Generate a throwaway keypair and discard the private key.
TMP_KEY_DIR=$(mktemp -d)
ssh-keygen -t ed25519 -f "$TMP_KEY_DIR/dummy" -N "" -q
DUMMY_SSH_KEY="$(cat "$TMP_KEY_DIR/dummy.pub")"
rm -rf "$TMP_KEY_DIR"

if [[ -z "${TAILSCALE_AUTHKEY:-}" ]]; then
  read -r -s -p "Tailscale auth key (tskey-auth-...): " TAILSCALE_AUTHKEY
  echo
fi

if [[ -z "$TAILSCALE_AUTHKEY" ]]; then
  echo "TAILSCALE_AUTHKEY is required." >&2
  exit 1
fi

echo ">>> Using:"
echo "    Resource group: $RG_NAME"
echo "    Location:       $LOCATION"
echo "    VM size:        $VM_SIZE"
echo "    Admin user:     $ADMIN_USERNAME"
echo "    Tailscale key:  (provided, ${#TAILSCALE_AUTHKEY} chars)"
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
      sshPublicKey="$DUMMY_SSH_KEY" \
      tailscaleAuthKey="$TAILSCALE_AUTHKEY" \
      vmSize="$VM_SIZE" \
  --output json \
  --query 'properties.outputs' | tee /tmp/rustdesk-deploy.json

echo
echo ">>> Done. VM is now installing Tailscale + Docker + RustDesk."
echo ">>> Give it ~3-5 minutes for cloud-init."
echo
echo ">>> Then fetch the new server key with:"
jq -r '.getKeyCommand.value' /tmp/rustdesk-deploy.json 2>/dev/null || true
echo
echo ">>> Configure RustDesk client: ID/Relay Server = rustdesk-azure (Tailscale MagicDNS)"
