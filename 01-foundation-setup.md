# Phase 1: Foundation Setup for Dell OptiPlex 7050

## **Hardware Preparation**

### **1.1 System Requirements Verification**
```bash
# Check system specifications
lscpu | grep -E "Model name|CPU\(s\)"
free -h
df -h /
cat /etc/redhat-release
```

### **1.2 Enable Virtualization**
```bash
# Check if virtualization is enabled
egrep -c '(vmx|svm)' /proc/cpuinfo

# If 0, enable virtualization in BIOS:
# 1. Reboot and enter BIOS (F2 or Del)
# 2. Find "Virtualization Technology" or "Intel VT-x"
# 3. Enable it
# 4. Save and exit
```

### **1.3 Install Required Packages**
```bash
# Update system
sudo dnf update -y

# Install virtualization packages
sudo dnf groupinstall "Virtualization" -y
sudo dnf install libvirt libvirt-client qemu-kvm virt-install virt-viewer -y

# Install additional tools
sudo dnf install ansible git wget curl jq yq -y

# Start and enable libvirt
sudo systemctl start libvirtd
sudo systemctl enable libvirtd
```

## **1.4 Network Planning**

### **VLAN Structure for Single Machine**
Since you have one physical machine, we'll create virtual networks:

```yaml
# network-design.yml
virtual_networks:
  management:
    name: "mgmt-net"
    subnet: "10.0.10.0/24"
    purpose: "Infrastructure management"
  
  security:
    name: "security-net" 
    subnet: "10.0.20.0/24"
    purpose: "Security Onion, OPNSense management"
  
  services:
    name: "services-net"
    subnet: "10.0.30.0/24" 
    purpose: "Application services"
  
  dmz:
    name: "dmz-net"
    subnet: "10.0.90.0/24"
    purpose: "External-facing services"
```

### **1.5 Create Virtual Networks**
```bash
# Create virtual networks
sudo virsh net-define <<EOF
<network>
  <name>mgmt-net</name>
  <forward mode='nat'/>
  <bridge name='virbr1' stp='on' delay='0'/>
  <ip address='10.0.10.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='10.0.10.100' end='10.0.10.200'/>
    </dhcp>
  </ip>
</network>
EOF

sudo virsh net-define <<EOF
<network>
  <name>security-net</name>
  <forward mode='nat'/>
  <bridge name='virbr2' stp='on' delay='0'/>
  <ip address='10.0.20.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='10.0.20.100' end='10.0.20.200'/>
    </dhcp>
  </ip>
</network>
EOF

sudo virsh net-define <<EOF
<network>
  <name>services-net</name>
  <forward mode='nat'/>
  <bridge name='virbr3' stp='on' delay='0'/>
  <ip address='10.0.30.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='10.0.30.100' end='10.0.30.200'/>
    </dhcp>
  </ip>
</network>
EOF

sudo virsh net-define <<EOF
<network>
  <name>dmz-net</name>
  <forward mode='nat'/>
  <bridge name='virbr4' stp='on' delay='0'/>
  <ip address='10.0.90.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='10.0.90.100' end='10.0.90.200'/>
    </dhcp>
  </ip>
</network>
EOF

# Start and autostart networks
sudo virsh net-start mgmt-net
sudo virsh net-autostart mgmt-net
sudo virsh net-start security-net
sudo virsh net-autostart security-net
sudo virsh net-start services-net
sudo virsh net-autostart services-net
sudo virsh net-start dmz-net
sudo virsh net-autostart dmz-net
```

## **1.6 Repository Setup**

### **Clone Base Framework**
```bash
# Create homelab directory
mkdir -p ~/homelab
cd ~/homelab

# Clone khuedoan's framework
git clone https://github.com/khuedoan/homelab.git base-framework
cd base-framework

# Add security-focused repositories as submodules
git submodule add https://github.com/n0one42/ansible-homelab.git security-stack
git submodule add https://github.com/threathunternotebook/SecurityOnion-Ansible-Playbooks.git security-onion
git submodule add https://github.com/ansible-community/ansible-vault.git vault-automation

# Initialize submodules
git submodule update --init --recursive
```

### **1.7 Create Custom Inventory**
```yaml
# inventory/homelab.yml
all:
  children:
    virtual_machines:
      hosts:
        opnsense-fw:
          ansible_host: 10.0.10.1
          role: firewall
          vm_specs:
            vcpus: 2
            memory: 2048
            disk: 20
          networks:
            - name: mgmt-net
              ip: 10.0.10.1
            - name: security-net
              ip: 10.0.20.1
            - name: services-net
              ip: 10.0.30.1
            - name: dmz-net
              ip: 10.0.90.1
        
        security-onion:
          ansible_host: 10.0.20.10
          role: ids
          vm_specs:
            vcpus: 4
            memory: 8192
            disk: 100
          networks:
            - name: security-net
              ip: 10.0.20.10
        
        vault-server:
          ansible_host: 10.0.30.10
          role: secrets
          vm_specs:
            vcpus: 2
            memory: 4096
            disk: 50
          networks:
            - name: services-net
              ip: 10.0.30.10
        
        authentik-server:
          ansible_host: 10.0.30.11
          role: identity
          vm_specs:
            vcpus: 2
            memory: 2048
            disk: 30
          networks:
            - name: services-net
              ip: 10.0.30.11
        
        dns-server:
          ansible_host: 10.0.30.12
          role: dns
          vm_specs:
            vcpus: 1
            memory: 1024
            disk: 20
          networks:
            - name: services-net
              ip: 10.0.30.12
        
        k3s-master:
          ansible_host: 10.0.30.20
          role: kubernetes_master
          vm_specs:
            vcpus: 4
            memory: 8192
            disk: 100
          networks:
            - name: services-net
              ip: 10.0.30.20
        
        k3s-worker:
          ansible_host: 10.0.30.21
          role: kubernetes_worker
          vm_specs:
            vcpus: 2
            memory: 4096
            disk: 50
          networks:
            - name: services-net
              ip: 10.0.30.21

  vars:
    ansible_user: root
    ansible_ssh_private_key_file: ~/.ssh/id_rsa
    domain: homelab.local
    timezone: UTC
```

## **1.8 SSH Key Setup**
```bash
# Generate SSH key if not exists
ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""

# Copy public key to authorized_keys
cat ~/.ssh/id_rsa.pub >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

## **1.9 Create VM Creation Script**
```bash
# scripts/create-vms.sh
#!/bin/bash

# Create base VM image
create_base_image() {
    sudo virt-install \
        --name ubuntu-base \
        --ram 2048 \
        --disk path=/var/lib/libvirt/images/ubuntu-base.qcow2,size=20 \
        --vcpus 2 \
        --os-variant ubuntu20.04 \
        --network network=mgmt-net \
        --graphics vnc \
        --location 'http://archive.ubuntu.com/ubuntu/dists/focal/main/installer-amd64/' \
        --extra-args 'console=ttyS0,115200n8 serial' \
        --noautoconsole
}

# Create VMs from base image
create_vm() {
    local name=$1
    local ip=$2
    local vcpus=$3
    local memory=$4
    local disk=$5
    local network=$6
    
    sudo virt-clone \
        --original ubuntu-base \
        --name $name \
        --file /var/lib/libvirt/images/$name.qcow2
    
    # Resize disk if needed
    if [ $disk -gt 20 ]; then
        sudo qemu-img resize /var/lib/libvirt/images/$name.qcow2 ${disk}G
    fi
    
    # Update VM specs
    sudo virsh setvcpus $name $vcpus --config
    sudo virsh setmaxmem $name ${memory}M --config
    sudo virsh setmem $name ${memory}M --config
    
    # Start VM
    sudo virsh start $name
}

# Main execution
echo "Creating base Ubuntu image..."
create_base_image

echo "Waiting for base image creation to complete..."
sleep 300

echo "Creating VMs..."
create_vm "opnsense-fw" "10.0.10.1" 2 2048 20 "mgmt-net"
create_vm "security-onion" "10.0.20.10" 4 8192 100 "security-net"
create_vm "vault-server" "10.0.30.10" 2 4096 50 "services-net"
create_vm "authentik-server" "10.0.30.11" 2 2048 30 "services-net"
create_vm "dns-server" "10.0.30.12" 1 1024 20 "services-net"
create_vm "k3s-master" "10.0.30.20" 4 8192 100 "services-net"
create_vm "k3s-worker" "10.0.30.21" 2 4096 50 "services-net"

echo "VM creation complete!"
```

## **1.10 Verification Commands**
```bash
# Check VM status
sudo virsh list --all

# Check network status
sudo virsh net-list --all

# Test connectivity
ping -c 3 10.0.10.1
ping -c 3 10.0.20.10
ping -c 3 10.0.30.10

# Check disk usage
df -h /var/lib/libvirt/images/
```

## **Next Steps**
After completing Phase 1:
1. Run the VM creation script
2. Verify all VMs are running and accessible
3. Proceed to Phase 2: Core Infrastructure Deployment
