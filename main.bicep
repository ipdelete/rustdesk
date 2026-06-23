@description('Azure region.')
param location string = resourceGroup().location

@description('Admin username (used only for the local Linux account; SSH happens via Tailscale SSH).')
param adminUsername string = 'azureuser'

@description('Tailscale auth key (tskey-auth-...). Generate at https://login.tailscale.com/admin/settings/keys with short expiry.')
@secure()
param tailscaleAuthKey string

@description('SSH public key (required by Azure API; port 22 is blocked by NSG and ufw).')
@secure()
param sshPublicKey string

@description('VM size.')
param vmSize string = 'Standard_B1s'

var prefix = 'rustdesk-priv'
var vnetName = '${prefix}-vnet'
var subnetName = 'default'
var nsgName = '${prefix}-nsg'
var natGwName = '${prefix}-natgw'
var natPipName = '${prefix}-natgw-pip'
var nicName = '${prefix}-nic'
var vmName = '${prefix}-vm'

var cloudInitRaw = loadTextContent('./cloud-init.yaml')
var cloudInit = replace(cloudInitRaw, '__TAILSCALE_AUTHKEY__', tailscaleAuthKey)

// NSG: default-deny inbound from internet. Default rules allow intra-VNet only.
// No inbound allow rules. SSH/RustDesk traffic arrives via the Tailscale tunnel.
resource nsg 'Microsoft.Network/networkSecurityGroups@2023-11-01' = {
  name: nsgName
  location: location
  properties: {
    securityRules: []
  }
}

resource natPip 'Microsoft.Network/publicIPAddresses@2023-11-01' = {
  name: natPipName
  location: location
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource natGw 'Microsoft.Network/natGateways@2023-11-01' = {
  name: natGwName
  location: location
  sku: { name: 'Standard' }
  properties: {
    idleTimeoutInMinutes: 10
    publicIpAddresses: [
      { id: natPip.id }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [ '10.30.0.0/16' ]
    }
    subnets: [
      {
        name: subnetName
        properties: {
          addressPrefix: '10.30.1.0/24'
          networkSecurityGroup: { id: nsg.id }
          natGateway: { id: natGw.id }
        }
      }
    ]
  }
}

resource nic 'Microsoft.Network/networkInterfaces@2023-11-01' = {
  name: nicName
  location: location
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: { id: '${vnet.id}/subnets/${subnetName}' }
          privateIPAllocationMethod: 'Dynamic'
          // No publicIPAddress: VM has zero inbound exposure from the internet.
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-03-01' = {
  name: vmName
  location: location
  properties: {
    hardwareProfile: { vmSize: vmSize }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        managedDisk: { storageAccountType: 'Standard_LRS' }
      }
    }
    osProfile: {
      computerName: 'rustdesk-azure'
      adminUsername: adminUsername
      customData: base64(cloudInit)
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    networkProfile: {
      networkInterfaces: [ { id: nic.id } ]
    }
  }
}

output natGatewayEgressIp string = natPip.properties.ipAddress
output tailscaleHostname string = 'rustdesk-azure'
output sshViaTailscale string = 'tailscale ssh ${adminUsername}@rustdesk-azure'
output getKeyCommand string = 'tailscale ssh ${adminUsername}@rustdesk-azure "sudo docker logs hbbs 2>&1 | grep -i Key:"'
output rustdeskIdServer string = 'rustdesk-azure  (Tailscale MagicDNS)'
