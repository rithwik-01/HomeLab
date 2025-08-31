# Comprehensive Homelab Setup Guide
## Security-Focused Infrastructure for Dell OptiPlex 7050

This guide provides a complete implementation of a security-focused homelab infrastructure adapted for a single Dell OptiPlex 7050 system with Core i7, 32GB RAM, and 1TB SSD running RHEL Linux.

**References**: This project is inspired by and adapted from [khuedoan/homelab](https://github.com/khuedoan/homelab) - a fully automated homelab from empty disk to running services with a single command.

## **Architecture Overview**

The homelab uses virtualization to create a multi-node environment on your single physical machine:

```
┌─────────────────────────────────────────────────────────────┐
│                    Dell OptiPlex 7050                       │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐           │
│  │ OPNSense FW │ │Security Onion│ │   K3s       │           │
│  │ 10.0.10.1   │ │ 10.0.20.10  │ │ 10.0.30.20  │           │
│  └─────────────┘ └─────────────┘ │ 10.0.30.21  │           │
│                                  └─────────────┘           │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐           │
│  │   Vault     │ │  Authentik  │ │   DNS       │           │
│  │ 10.0.30.10  │ │ 10.0.30.11  │ │ 10.0.30.12  │           │
│  └─────────────┘ └─────────────┘ └─────────────┘           │
└─────────────────────────────────────────────────────────────┘
```

### **Network Segmentation**
- **Management Network (10.0.10.0/24)**: Infrastructure management
- **Security Network (10.0.20.0/24)**: Security Onion monitoring
- **Services Network (10.0.30.0/24)**: Kubernetes cluster and applications
- **DMZ Network (10.0.90.0/24)**: External-facing services

### **Security Components**
- **OPNSense Firewall**: Network segmentation and security policies
- **HashiCorp Vault**: Centralized secrets management
- **Authentik**: Single Sign-On (SSO) for all services
- **Security Onion**: Network monitoring and threat detection
- **Technitium DNS**: Secure DNS with ad-blocking capabilities

### **Kubernetes Stack**
- **K3s**: Lightweight Kubernetes distribution
- **ArgoCD**: GitOps for application deployment
- **Cilium**: Advanced networking and security
- **Prometheus/Grafana**: Monitoring and observability
- **Cert-Manager**: Automated SSL certificate management

## **Hardware Requirements**

### **Minimum Requirements**
- **CPU**: Intel Core i7 (6th gen or newer) with VT-x enabled
- **RAM**: 32GB (16GB minimum)
- **Storage**: 1TB SSD (500GB minimum)
- **Network**: Gigabit Ethernet
- **OS**: RHEL Linux 8/9 (recommended) or compatible

### **Resource Allocation**
```
VM Name           | CPU | RAM  | Disk | Purpose
------------------|-----|------|------|------------------
OPNSense FW       | 2   | 2GB  | 20GB | Firewall
Security Onion    | 4   | 8GB  | 100GB| IDS/IPS
Vault Server      | 2   | 4GB  | 50GB | Secrets Management
Authentik Server  | 2   | 2GB  | 30GB | SSO
DNS Server        | 1   | 1GB  | 20GB | DNS Security
K3s Master        | 4   | 8GB  | 100GB| Kubernetes Control
K3s Worker        | 2   | 4GB  | 50GB | Kubernetes Worker
------------------|-----|------|------|------------------
Total             | 17  | 29GB | 370GB| 
```

## **Quick Start**

### **1. Prerequisites Check**
```bash
# Check virtualization support
egrep -c '(vmx|svm)' /proc/cpuinfo

# Check available memory
free -h

# Check available disk space
df -h /
```

### **2. Run Automated Deployment**
```bash
# Clone this repository
git clone <your-repo-url>
cd homelab-setup

# Make deployment script executable
chmod +x deploy-homelab.sh

# Run the deployment (requires sudo)
sudo ./deploy-homelab.sh
```

### **3. Manual Steps (After Automation)**
```bash
# 1. Configure DNS resolution
echo "10.0.30.20 homelab.local auth.homelab.local vault.homelab.local" >> /etc/hosts

# 2. Access ArgoCD and change admin password
kubectl port-forward -n argocd svc/argocd-server 8080:80
# Access http://localhost:8080
# Username: admin
# Password: $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)

# 3. Configure OPNSense firewall rules
# Access https://10.0.10.1
# Username: root
# Password: opnsense

# 4. Complete Security Onion installation
# Access Security Onion VM and complete manual setup
```

## **Phase-by-Phase Implementation**

### **Phase 1: Foundation Setup** (`01-foundation-setup.md`)
- System preparation and virtualization setup
- Virtual network creation
- Repository cloning and configuration
- SSH key setup

### **Phase 2: Core Infrastructure** (`02-core-infrastructure.md`)
- K3s cluster bootstrap
- Cilium CNI installation
- ArgoCD GitOps setup
- Monitoring stack deployment

### **Phase 3: Security Stack** (`03-security-stack.md`)
- HashiCorp Vault deployment
- Authentik SSO configuration
- Security Onion installation
- DNS security setup

## **Access Information**

After deployment, you can access the following services:

| Service | URL | Default Credentials |
|---------|-----|-------------------|
| ArgoCD | https://10.0.30.20:30080 | admin / (see deployment output) |
| Grafana | https://10.0.30.20:30080 (port-forward) | admin / (see deployment output) |
| Vault | https://10.0.30.20:30080 (port-forward) | (root token in vault-keys.json) |
| Authentik | https://auth.homelab.local | admin / (see deployment output) |
| Security Onion | https://10.0.20.10 | (configured during setup) |
| DNS Server | http://10.0.30.12:5380 | admin / admin |
| OPNSense | https://10.0.10.1 | root / opnsense |

## **Post-Deployment Configuration**

### **1. DNS Configuration**
```bash
# Add to /etc/hosts or configure local DNS
10.0.30.20 homelab.local
10.0.30.20 auth.homelab.local
10.0.30.20 vault.homelab.local
10.0.30.20 grafana.homelab.local
```

### **2. SSL Certificates**
```bash
# Cert-manager will automatically provision certificates
# Check certificate status
kubectl get certificates -A
kubectl get certificaterequests -A
```

### **3. Firewall Rules**
Configure OPNSense firewall rules for:
- Management access (SSH, HTTPS)
- Kubernetes cluster communication
- Security Onion monitoring traffic
- Service-to-service communication

### **4. Monitoring Dashboards**
Import dashboards in Grafana for:
- Kubernetes cluster monitoring
- Security Onion alerts
- Vault metrics
- Network traffic analysis

## **Security Features**

### **Network Security**
- VLAN segmentation with OPNSense
- Network policies in Kubernetes
- Cilium network security policies
- Security Onion IDS/IPS

### **Identity and Access Management**
- Authentik SSO for all services
- Vault for secrets management
- Kubernetes RBAC
- Certificate-based authentication

### **Monitoring and Alerting**
- Prometheus metrics collection
- Grafana dashboards
- Security Onion threat detection
- Centralized logging with Loki

### **Compliance and Hardening**
- Pod security policies
- Network policies
- Secrets encryption
- Audit logging

## **Maintenance and Updates**

### **Automated Updates**
```bash
# Update system packages
sudo dnf update -y

# Update Kubernetes components via ArgoCD
# Updates are managed through GitOps

# Update Vault
helm upgrade vault hashicorp/vault -n vault
```

### **Backup Strategy**
```bash
# Backup Vault
vault operator raft snapshot save /backup/vault-$(date +%Y%m%d).snapshot

# Backup Kubernetes resources
kubectl get all -A -o yaml > /backup/k8s-backup-$(date +%Y%m%d).yaml

# Backup VM configurations
virsh dumpxml <vm-name> > /backup/<vm-name>-$(date +%Y%m%d).xml
```

### **Monitoring and Alerts**
- Set up Grafana alerts for critical services
- Configure Security Onion alerting
- Monitor resource usage and performance
- Set up log retention policies

## **Troubleshooting**

### **Common Issues**

#### **VMs Not Starting**
```bash
# Check libvirt status
sudo systemctl status libvirtd

# Check VM status
sudo virsh list --all

# Check VM logs
sudo virsh console <vm-name>
```

#### **Kubernetes Cluster Issues**
```bash
# Check node status
kubectl get nodes

# Check pod status
kubectl get pods -A

# Check cluster events
kubectl get events --sort-by='.lastTimestamp'
```

#### **Vault Issues**
```bash
# Check Vault status
vault status

# Unseal Vault if needed
vault operator unseal <key>

# Check Vault logs
kubectl logs -n vault -l app.kubernetes.io/name=vault
```

### **Log Locations**
- **K3s**: `/var/log/k3s/`
- **Vault**: `kubectl logs -n vault`
- **Security Onion**: `/var/log/suricata/`
- **OPNSense**: Web interface → System → Log Files

## **Advanced Configuration**

### **High Availability**
- Configure Vault with multiple replicas
- Set up Kubernetes node redundancy
- Implement backup and disaster recovery

### **External Access**
- Configure reverse proxy for external access
- Set up VPN for secure remote access
- Implement proper firewall rules

### **Custom Applications**
- Deploy applications via ArgoCD
- Configure custom monitoring
- Set up CI/CD pipelines

## **Support and Resources**

### **Documentation**
- [K3s Documentation](https://docs.k3s.io/)
- [HashiCorp Vault Documentation](https://www.vaultproject.io/docs)
- [Authentik Documentation](https://goauthentik.io/docs/)
- [Security Onion Documentation](https://docs.securityonion.net/)
- [OPNSense Documentation](https://docs.opnsense.org/)

### **Community**
- [K3s Community](https://github.com/k3s-io/k3s)
- [HashiCorp Community](https://discuss.hashicorp.com/)
- [Security Onion Community](https://github.com/Security-Onion-Solutions/securityonion)

## **License**

This project is licensed under the MIT License - see the LICENSE file for details.

## **Contributing**

Contributions are welcome! Please feel free to submit a Pull Request.

---

**Note**: This setup provides enterprise-grade security and automation capabilities suitable for learning, testing, and even small business production workloads. Always follow security best practices and keep systems updated.
