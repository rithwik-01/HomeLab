#!/bin/bash

# Comprehensive Homelab Deployment Script for Dell OptiPlex 7050
# Security-Focused Infrastructure with GitOps Automation

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
DOMAIN="homelab.local"
K3S_TOKEN="SECRET123"
VAULT_KEYS_FILE="vault-keys.json"

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

# Check prerequisites
check_prerequisites() {
    log "Checking prerequisites..."
    
    # Check if running as root or with sudo
    if [[ $EUID -ne 0 ]]; then
        error "This script must be run as root or with sudo"
    fi
    
    # Check virtualization support
    if ! egrep -c '(vmx|svm)' /proc/cpuinfo > /dev/null; then
        error "Virtualization not supported. Enable VT-x in BIOS."
    fi
    
    # Check available memory
    local mem_gb=$(free -g | awk '/^Mem:/{print $2}')
    if [[ $mem_gb -lt 16 ]]; then
        warn "Less than 16GB RAM detected. Some services may be slow."
    fi
    
    # Check available disk space
    local disk_gb=$(df -BG / | awk 'NR==2{print $4}' | sed 's/G//')
    if [[ $disk_gb -lt 100 ]]; then
        error "Less than 100GB free space. Need more disk space."
    fi
    
    log "Prerequisites check passed"
}

# Phase 1: Foundation Setup
phase1_foundation() {
    log "Starting Phase 1: Foundation Setup"
    
    # Update system
    log "Updating system packages..."
    dnf update -y
    
    # Install virtualization packages
    log "Installing virtualization packages..."
    dnf groupinstall "Virtualization" -y
    dnf install libvirt libvirt-client qemu-kvm virt-install virt-viewer -y
    
    # Install additional tools
    log "Installing additional tools..."
    dnf install ansible git wget curl jq yq -y
    
    # Start and enable libvirt
    log "Starting libvirt service..."
    systemctl start libvirtd
    systemctl enable libvirtd
    
    # Create virtual networks
    log "Creating virtual networks..."
    create_virtual_networks
    
    # Setup SSH keys
    log "Setting up SSH keys..."
    setup_ssh_keys
    
    # Clone repositories
    log "Cloning repositories..."
    setup_repositories
    
    log "Phase 1 completed successfully"
}

# Create virtual networks
create_virtual_networks() {
    local networks=(
        "mgmt-net:10.0.10.1:255.255.255.0:10.0.10.100:10.0.10.200"
        "security-net:10.0.20.1:255.255.255.0:10.0.20.100:10.0.20.200"
        "services-net:10.0.30.1:255.255.255.0:10.0.30.100:10.0.30.200"
        "dmz-net:10.0.90.1:255.255.255.0:10.0.90.100:10.0.90.200"
    )
    
    for network in "${networks[@]}"; do
        IFS=':' read -r name ip netmask start end <<< "$network"
        
        virsh net-define <<EOF
<network>
  <name>$name</name>
  <forward mode='nat'/>
  <bridge name='virbr${name: -1}' stp='on' delay='0'/>
  <ip address='$ip' netmask='$netmask'>
    <dhcp>
      <range start='$start' end='$end'/>
    </dhcp>
  </ip>
</network>
EOF
        
        virsh net-start "$name"
        virsh net-autostart "$name"
        log "Created network: $name"
    done
}

# Setup SSH keys
setup_ssh_keys() {
    if [[ ! -f ~/.ssh/id_rsa ]]; then
        ssh-keygen -t rsa -b 4096 -f ~/.ssh/id_rsa -N ""
    fi
    
    cat ~/.ssh/id_rsa.pub >> ~/.ssh/authorized_keys
    chmod 600 ~/.ssh/authorized_keys
}

# Setup repositories
setup_repositories() {
    mkdir -p ~/homelab
    cd ~/homelab
    
    if [[ ! -d base-framework ]]; then
        git clone https://github.com/khuedoan/homelab.git base-framework
        cd base-framework
        
        git submodule add https://github.com/n0one42/ansible-homelab.git security-stack
        git submodule add https://github.com/threathunternotebook/SecurityOnion-Ansible-Playbooks.git security-onion
        git submodule add https://github.com/ansible-community/ansible-vault.git vault-automation
        
        git submodule update --init --recursive
    fi
}

# Phase 2: VM Creation and OS Installation
phase2_vm_creation() {
    log "Starting Phase 2: VM Creation and OS Installation"
    
    # Create base VM image
    log "Creating base RHEL VM image..."
    create_base_vm_image
    
    # Wait for base image creation
    log "Waiting for base image creation to complete..."
    sleep 300
    
    # Create VMs from base image
    log "Creating VMs from base image..."
    create_vms_from_base
    
    # Wait for VMs to be ready
    log "Waiting for VMs to be ready..."
    wait_for_vms
    
    log "Phase 2 completed successfully"
}

# Create base VM image
create_base_vm_image() {
    virt-install \
        --name rhel-base \
        --ram 2048 \
        --disk path=/var/lib/libvirt/images/rhel-base.qcow2,size=20 \
        --vcpus 2 \
        --os-variant rhel9.0 \
        --network network=mgmt-net \
        --graphics vnc \
        --location 'https://cdn.redhat.com/content/dist/rhel9/9/x86_64/baseos/os/' \
        --extra-args 'console=ttyS0,115200n8 serial inst.ks=https://raw.githubusercontent.com/khuedoan/homelab/main/ansible/roles/pxe/templates/kickstart.cfg.j2' \
        --noautoconsole
}

# Create VMs from base image
create_vms_from_base() {
    local vms=(
        "opnsense-fw:10.0.10.1:2:2048:20:mgmt-net"
        "security-onion:10.0.20.10:4:8192:100:security-net"
        "vault-server:10.0.30.10:2:4096:50:services-net"
        "authentik-server:10.0.30.11:2:2048:30:services-net"
        "dns-server:10.0.30.12:1:1024:20:services-net"
        "k3s-master:10.0.30.20:4:8192:100:services-net"
        "k3s-worker:10.0.30.21:2:4096:50:services-net"
    )
    
    for vm in "${vms[@]}"; do
        IFS=':' read -r name ip vcpus memory disk network <<< "$vm"
        
        virt-clone \
            --original rhel-base \
            --name "$name" \
            --file "/var/lib/libvirt/images/$name.qcow2"
        
        if [[ $disk -gt 20 ]]; then
            qemu-img resize "/var/lib/libvirt/images/$name.qcow2" "${disk}G"
        fi
        
        virsh setvcpus "$name" "$vcpus" --config
        virsh setmaxmem "$name" "${memory}M" --config
        virsh setmem "$name" "${memory}M" --config
        
        virsh start "$name"
        log "Created VM: $name"
    done
}

# Wait for VMs to be ready
wait_for_vms() {
    local vms=("opnsense-fw" "security-onion" "vault-server" "authentik-server" "dns-server" "k3s-master" "k3s-worker")
    
    for vm in "${vms[@]}"; do
        log "Waiting for VM $vm to be ready..."
        while ! ping -c 1 -W 5 "$(get_vm_ip "$vm")" > /dev/null 2>&1; do
            sleep 10
        done
        log "VM $vm is ready"
    done
}

# Get VM IP address
get_vm_ip() {
    local vm_name=$1
    case $vm_name in
        "opnsense-fw") echo "10.0.10.1" ;;
        "security-onion") echo "10.0.20.10" ;;
        "vault-server") echo "10.0.30.10" ;;
        "authentik-server") echo "10.0.30.11" ;;
        "dns-server") echo "10.0.30.12" ;;
        "k3s-master") echo "10.0.30.20" ;;
        "k3s-worker") echo "10.0.30.21" ;;
        *) echo "unknown" ;;
    esac
}

# Phase 3: Kubernetes Cluster Setup
phase3_kubernetes() {
    log "Starting Phase 3: Kubernetes Cluster Setup"
    
    # Install K3s on master
    log "Installing K3s on master node..."
    install_k3s_master
    
    # Install K3s on worker
    log "Installing K3s on worker node..."
    install_k3s_worker
    
    # Install additional components
    log "Installing additional Kubernetes components..."
    install_kubernetes_components
    
    log "Phase 3 completed successfully"
}

# Install K3s on master
install_k3s_master() {
    ssh -o StrictHostKeyChecking=no root@10.0.30.20 << 'EOF'
        # Install K3s on RHEL
        curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server" sh -s - \
          --token=SECRET123 \
          --flannel-backend=none \
          --disable-network-policy \
          --write-kubeconfig-mode=644 \
          --tls-san=10.0.30.20 \
          --node-ip=10.0.30.20 \
          --selinux
        
        # Enable and start K3s service
        sudo systemctl enable k3s
        sudo systemctl start k3s
        
        # Copy kubeconfig
        sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
        sudo chown $USER:$USER ~/.kube/config
        
        # Wait for K3s to be ready
        sudo kubectl wait --for=condition=ready node --all --timeout=300s
EOF
}

# Install K3s on worker
install_k3s_worker() {
    ssh -o StrictHostKeyChecking=no root@10.0.30.21 << 'EOF'
        # Install K3s agent on RHEL
        curl -sfL https://get.k3s.io | K3S_URL=https://10.0.30.20:6443 \
          K3S_TOKEN=SECRET123 sh -s - agent \
          --node-ip=10.0.30.21 \
          --flannel-backend=none \
          --selinux
        
        # Enable and start K3s agent service
        sudo systemctl enable k3s-agent
        sudo systemctl start k3s-agent
        
        # Wait for agent to join cluster
        sleep 30
EOF
}

# Install Kubernetes components
install_kubernetes_components() {
    # Copy kubeconfig from master
    scp root@10.0.30.20:~/.kube/config ~/.kube/config
    
    # Install Helm
    curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
    
    # Install Cilium
    helm repo add cilium https://helm.cilium.io/
    helm repo update
    
    helm install cilium cilium/cilium \
      --namespace kube-system \
      --set kubeProxyReplacement=strict \
      --set k8sServiceHost=10.0.30.20 \
      --set k8sServicePort=6443 \
      --set ipam.mode=kubernetes \
      --set tunnel=vxlan \
      --set enableIPv4Masquerade=true \
      --set enableIPv6Masquerade=false \
      --set enablePrometheusMetrics=true \
      --set operator.prometheus.enabled=true
    
    # Install ArgoCD
    kubectl create namespace argocd
    kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
    
    # Install cert-manager
    kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml
    
    # Install monitoring stack
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
    kubectl create namespace monitoring
    
    helm install prometheus prometheus-community/kube-prometheus-stack \
      --namespace monitoring \
      --set grafana.enabled=true
    
    # Install ingress controller
    helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
    helm install ingress-nginx ingress-nginx/ingress-nginx \
      --namespace ingress-nginx \
      --create-namespace \
      --set controller.service.type=NodePort \
      --set controller.service.nodePorts.http=30080 \
      --set controller.service.nodePorts.https=30443
}

# Phase 4: Security Stack Deployment
phase4_security_stack() {
    log "Starting Phase 4: Security Stack Deployment"
    
    # Deploy Vault
    log "Deploying HashiCorp Vault..."
    deploy_vault
    
    # Deploy Authentik
    log "Deploying Authentik..."
    deploy_authentik
    
    # Deploy Security Onion
    log "Deploying Security Onion..."
    deploy_security_onion
    
    # Deploy DNS server
    log "Deploying DNS server..."
    deploy_dns_server
    
    log "Phase 4 completed successfully"
}

# Deploy Vault
deploy_vault() {
    helm repo add hashicorp https://helm.releases.hashicorp.com
    helm repo update
    
    kubectl create namespace vault
    
    helm install vault hashicorp/vault \
      --namespace vault \
      --set server.ha.enabled=true \
      --set server.ha.replicas=3 \
      --set server.ha.config='
        ui = true
        listener "tcp" {
          tls_disable = 1
          address = "[::]:8200"
          cluster_address = "[::]:8201"
        }
        storage "file" {
          path = "/vault/data"
        }
        service_registration "kubernetes" {}
      '
    
    # Wait for Vault to be ready
    kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=vault -n vault --timeout=300s
    
    # Initialize Vault
    kubectl port-forward -n vault svc/vault 8200:8200 &
    sleep 10
    
    export VAULT_ADDR='http://localhost:8200'
    vault operator init -key-shares=5 -key-threshold=3 -format=json > "$VAULT_KEYS_FILE"
    
    # Unseal Vault
    vault operator unseal $(jq -r '.unseal_keys_b64[0]' "$VAULT_KEYS_FILE")
    vault operator unseal $(jq -r '.unseal_keys_b64[1]' "$VAULT_KEYS_FILE")
    vault operator unseal $(jq -r '.unseal_keys_b64[2]' "$VAULT_KEYS_FILE")
    
    # Login and configure
    vault login $(jq -r '.root_token' "$VAULT_KEYS_FILE")
    vault secrets enable -path=homelab kv-v2
    vault secrets enable pki
}

# Deploy Authentik
deploy_authentik() {
    helm repo add authentik https://charts.goauthentik.io
    helm repo update
    
    kubectl create namespace authentik
    
    helm install authentik authentik/authentik \
      --namespace authentik \
      --set authentik.secret_key="$(openssl rand -hex 32)" \
      --set postgresql.enabled=true \
      --set postgresql.postgresqlPassword="$(openssl rand -base64 32)" \
      --set redis.enabled=true \
      --set redis.auth.password="$(openssl rand -base64 32)" \
      --set service.type=ClusterIP \
      --set ingress.enabled=true \
      --set ingress.className=nginx \
      --set ingress.hosts[0].host="auth.$DOMAIN" \
      --set ingress.hosts[0].paths[0].path=/ \
      --set ingress.hosts[0].paths[0].pathType=Prefix
}

# Deploy Security Onion
deploy_security_onion() {
    ssh -o StrictHostKeyChecking=no root@10.0.20.10 << 'EOF'
        # Install Security Onion
        wget https://github.com/Security-Onion-Solutions/securityonion/releases/download/2.4.0/securityonion-2.4.0-20231218.iso
        # Note: Manual installation required for Security Onion
        echo "Security Onion ISO downloaded. Manual installation required."
EOF
}

# Deploy DNS server
deploy_dns_server() {
    ssh -o StrictHostKeyChecking=no root@10.0.30.12 << 'EOF'
        # Install Docker on RHEL
        sudo dnf config-manager --add-repo=https://download.docker.com/linux/centos/docker-ce.repo
        sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
        
        # Start and enable Docker
        sudo systemctl start docker
        sudo systemctl enable docker
        
        # Add user to docker group
        sudo usermod -aG docker $USER
        
        # Run Technitium DNS
        docker run -d \
          --name technitium-dns \
          --restart=unless-stopped \
          -p 53:53/udp \
          -p 53:53/tcp \
          -p 5380:5380 \
          -v technitium-dns:/etc/dns \
          technitium/dns-server
EOF
}

# Phase 5: Final Configuration and Testing
phase5_final_config() {
    log "Starting Phase 5: Final Configuration and Testing"
    
    # Create application namespaces
    log "Creating application namespaces..."
    kubectl create namespace security-services
    kubectl create namespace identity-services
    kubectl create namespace monitoring-services
    kubectl create namespace application-services
    
    # Label namespaces
    kubectl label namespace security-services security-zone=high
    kubectl label namespace identity-services security-zone=high
    kubectl label namespace monitoring-services security-zone=medium
    kubectl label namespace application-services security-zone=low
    
    # Test cluster functionality
    log "Testing cluster functionality..."
    test_cluster_functionality
    
    # Display access information
    display_access_info
    
    log "Phase 5 completed successfully"
}

# Test cluster functionality
test_cluster_functionality() {
    # Test basic functionality
    kubectl run test-pod --image=nginx --port=80
    kubectl wait --for=condition=ready pod test-pod --timeout=60s
    
    # Test networking
    kubectl exec test-pod -- curl -I http://kubernetes.default.svc
    
    # Cleanup
    kubectl delete pod test-pod
}

# Display access information
display_access_info() {
    log "Homelab deployment completed successfully!"
    echo
    echo "Access Information:"
    echo "=================="
    echo "Kubernetes Dashboard: https://10.0.30.20:30443"
    echo "ArgoCD: https://10.0.30.20:30080"
    echo "Grafana: https://10.0.30.20:30080 (port-forward from monitoring namespace)"
    echo "Vault: https://10.0.30.20:30080 (port-forward from vault namespace)"
    echo "Authentik: https://auth.$DOMAIN"
    echo "Security Onion: https://10.0.20.10"
    echo "DNS Server: http://10.0.30.12:5380"
    echo "OPNSense: https://10.0.10.1"
    echo
    echo "Default Credentials:"
    echo "==================="
    echo "ArgoCD: admin / $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)"
    echo "Vault Root Token: $(jq -r '.root_token' "$VAULT_KEYS_FILE")"
    echo "DNS Server: admin / admin"
    echo "OPNSense: root / opnsense"
    echo
    echo "Important Files:"
    echo "==============="
    echo "Vault Keys: $VAULT_KEYS_FILE (KEEP THIS SAFE!)"
    echo "Kubeconfig: ~/.kube/config"
    echo
    echo "Next Steps:"
    echo "==========="
    echo "1. Configure DNS resolution for $DOMAIN"
    echo "2. Set up SSL certificates with cert-manager"
    echo "3. Configure firewall rules in OPNSense"
    echo "4. Set up monitoring dashboards in Grafana"
    echo "5. Configure SSO integration with Authentik"
}

# Main execution
main() {
    log "Starting Comprehensive Homelab Deployment"
    log "Hardware: Dell OptiPlex 7050 (Core i7, 32GB RAM, 1TB SSD)"
    log "Domain: $DOMAIN"
    
    check_prerequisites
    phase1_foundation
    phase2_vm_creation
    phase3_kubernetes
    phase4_security_stack
    phase5_final_config
    
    log "Homelab deployment completed successfully!"
}

# Run main function
main "$@"
