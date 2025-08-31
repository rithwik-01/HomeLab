# Comprehensive Homelab Setup Guide
## Security-Focused Infrastructure with GitOps Automation

This guide combines the best practices from khuedoan's automated homelab framework with your specific security-focused tech stack to create a fully automated, enterprise-grade homelab environment.

## **Architecture Overview**

Your homelab will feature a layered security approach:
- **Network Security**: OPNSense firewall with VLAN segmentation
- **Identity Management**: Authentik for SSO across all services
- **Secrets Management**: HashiCorp Vault for centralized secret storage
- **Network Monitoring**: Security Onion for threat detection and analysis
- **DNS Security**: Technitium DNS with ad-blocking and security features
- **Infrastructure Automation**: Ansible for configuration management
- **GitOps**: ArgoCD for application deployment and management

## **Prerequisites**

### **Hardware Requirements**
- **Minimum**: 3-4 small form factor PCs or VMs
  - CPU: Intel i5 or AMD Ryzen 5 (6th gen or newer)
  - RAM: 16-32GB per node
  - Storage: 256GB SSD minimum, 1TB recommended
  - Network: Gigabit Ethernet

### **Network Infrastructure**
- Managed switch with VLAN support (TP-Link TL-SG3428MP or similar)
- Router with bridge mode capability
- Domain name (for certificates and external access)
- Cloudflare account (for DNS and tunneling)

### **Software Prerequisites**
- Ansible 2.9+ on control machine
- Git for version control
- SSH key pair for automation
- 1Password or Bitwarden for initial secret management

## **Phase 1: Foundation Setup**

### **1.1 Repository Structure**
Create your homelab repository based on khuedoan's framework:

```bash
# Clone and customize the base framework
git clone https://github.com/khuedoan/homelab.git my-homelab
cd my-homelab

# Add security-focused repositories as submodules
git submodule add https://github.com/n0one42/ansible-homelab.git security-stack
git submodule add https://github.com/threathunternotebook/SecurityOnion-Ansible-Playbooks.git security-onion
git submodule add https://github.com/ansible-community/ansible-vault.git vault-automation
```

### **1.2 Network Planning**
Design your VLAN structure:

```yaml
# network-design.yml
vlans:
  management:
    id: 10
    subnet: "10.0.10.0/24"
    purpose: "Infrastructure management"
  
  security:
    id: 20
    subnet: "10.0.20.0/24" 
    purpose: "Security Onion, OPNSense management"
  
  services:
    id: 30
    subnet: "10.0.30.0/24"
    purpose: "Application services"
  
  dmz:
    id: 90
    subnet: "10.0.90.0/24"
    purpose: "External-facing services"
```

### **1.3 Initial Configuration**
Run the khuedoan configuration script and adapt for your environment:

```bash
make configure
```

Modify the generated inventory to include your security infrastructure:

```yaml
# inventory/prod.yml
all:
  children:
    metal:
      hosts:
        opnsense-fw:
          ansible_host: 10.0.10.1
          role: firewall
          interfaces:
            - wan: "dhcp"
            - lan: "10.0.10.1/24"
            - security: "10.0.20.1/24"
            - services: "10.0.30.1/24"
            - dmz: "10.0.90.1/24"
        
        security-onion:
          ansible_host: 10.0.20.10
          role: ids
          specs:
            vcpus: 4
            memory: 16384
            disk: 500
        
        vault-server:
          ansible_host: 10.0.30.10
          role: secrets
          specs:
            vcpus: 2
            memory: 8192
            disk: 100
        
        authentik-server:
          ansible_host: 10.0.30.11
          role: identity
          specs:
            vcpus: 2
            memory: 4096
            disk: 50
        
        dns-server:
          ansible_host: 10.0.30.12
          role: dns
          specs:
            vcpus: 1
            memory: 2048
            disk: 20
```

## **Phase 2: Core Infrastructure Deployment**

### **2.1 Network and Firewall Setup**
Deploy OPNSense with automated configuration:

```bash
# Install OPNSense automation collection
ansible-galaxy collection install ansibleguy.opnsense

# Create OPNSense configuration playbook
ansible-playbook playbooks/01-network-infrastructure.yml
```

### **2.2 Base OS Provisioning**
Leverage khuedoan's PXE boot automation for consistent OS deployment:

```bash
# Configure PXE boot for automated OS installation
make metal

# This will:
# - Set up DHCP/TFTP server
# - Configure automated Fedora/Ubuntu installation
# - Apply base security hardening
# - Install Docker and Kubernetes prerequisites
```

### **2.3 Kubernetes Cluster Bootstrap**
Initialize the K3s cluster with security enhancements:

```bash
# Bootstrap Kubernetes cluster
make cluster

# This includes:
# - K3s installation with Cilium CNI
# - Cert-manager for automated certificates  
# - ArgoCD for GitOps
# - External DNS integration
```

## **Phase 3: Security Stack Implementation**

### **3.1 HashiCorp Vault Deployment**
Deploy Vault as the central secrets management system:

```yaml
# cluster/apps/vault/values.yaml
vault:
  server:
    ha:
      enabled: true
      replicas: 3
    dataStorage:
      enabled: true
      size: 10Gi
      storageClass: ceph-block
  injector:
    enabled: true
  ui:
    enabled: true
    serviceType: ClusterIP
```

```bash
# Deploy Vault with Ansible automation
ansible-playbook -i inventory/prod.yml playbooks/02-vault-deployment.yml

# Initialize and configure Vault
ansible-playbook -i inventory/prod.yml playbooks/03-vault-setup.yml
```

### **3.2 Authentik Identity Provider**
Configure centralized authentication:

```yaml
# cluster/apps/authentik/application.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: authentik
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://charts.goauthentik.io
    chart: authentik
    targetRevision: 2024.8.3
    helm:
      values: |
        authentik:
          secret_key: "{{ vault_authentik_secret_key }}"
          postgresql:
            password: "{{ vault_postgresql_password }}"
          redis:
            password: "{{ vault_redis_password }}"
```

### **3.3 Technitium DNS Server**
Deploy secure DNS with ad-blocking capabilities:

```bash
# Deploy Technitium DNS via Ansible
ansible-playbook -i inventory/prod.yml playbooks/04-dns-server.yml

# Configure DNS policies and security features
ansible-playbook -i inventory/prod.yml playbooks/05-dns-security.yml
```

### **3.4 Security Onion Deployment**
Set up network monitoring and threat detection:

```bash
# Deploy Security Onion infrastructure
ansible-playbook -i inventory/prod.yml security-onion/seconion-distributed-cluster-playbook.yml

# Configure management node
ansible-playbook -i inventory/prod.yml security-onion/seconion-custom-config-managernode.yml

# Setup monitoring sensors
ansible-playbook -i inventory/prod.yml security-onion/seconion-custom-config-sensornode.yml
```

## **Phase 4: Service Integration and Security**

### **4.1 Single Sign-On Configuration**
Integrate all services with Authentik for centralized authentication:

```yaml
# ansible/roles/sso-integration/tasks/main.yml
- name: Configure Authentik OIDC providers
  uri:
    url: "https://authentik.{{ domain }}/api/v3/providers/oauth2/"
    method: POST
    headers:
      Authorization: "Bearer {{ authentik_api_token }}"
    body_format: json
    body:
      name: "{{ item.name }}"
      client_id: "{{ item.client_id }}"
      redirect_uris: "{{ item.redirect_uris }}"
  loop:
    - name: "Grafana"
      client_id: "grafana"
      redirect_uris: ["https://grafana.{{ domain }}/login/generic_oauth"]
    - name: "Gitea"
      client_id: "gitea"
      redirect_uris: ["https://git.{{ domain }}/user/oauth2/authentik/callback"]
```

### **4.2 Vault Integration**
Configure Vault to provide secrets for all services:

```yaml
# ansible/roles/vault-integration/tasks/main.yml
- name: Enable KV secrets engine
  uri:
    url: "{{ vault_url }}/v1/sys/mounts/homelab"
    method: POST
    headers:
      X-Vault-Token: "{{ vault_token }}"
    body_format: json
    body:
      type: "kv-v2"

- name: Store service secrets
  uri:
    url: "{{ vault_url }}/v1/homelab/data/{{ item.path }}"
    method: POST
    headers:
      X-Vault-Token: "{{ vault_token }}"
    body_format: json
    body:
      data: "{{ item.secrets }}"
  loop:
    - path: "authentik"
      secrets:
        secret_key: "{{ authentik_secret_key }}"
        postgres_password: "{{ postgres_password }}"
    - path: "grafana"
      secrets:
        admin_password: "{{ grafana_admin_password }}"
```

### **4.3 Network Security Policies**
Configure network segmentation and security policies:

```yaml
# cluster/networking/network-policies.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: security-isolation
spec:
  podSelector:
    matchLabels:
      security-zone: "high"
  policyTypes:
  - Ingress
  - Egress
  ingress:
  - from:
    - namespaceSelector:
        matchLabels:
          name: "authentik"
  egress:
  - to:
    - namespaceSelector:
        matchLabels:
          name: "vault"
```

## **Phase 5: Monitoring and Alerting**

### **5.1 Security Monitoring Integration**
Connect Security Onion with your monitoring stack:

```yaml
# cluster/apps/grafana/dashboards/security-onion.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: security-onion-dashboard
data:
  security-onion.json: |
    {
      "dashboard": {
        "title": "Security Onion Monitoring",
        "panels": [
          {
            "title": "Network Intrusions",
            "type": "stat",
            "targets": [
              {
                "expr": "sum(rate(suricata_alerts_total[5m]))"
              }
            ]
          }
        ]
      }
    }
```

### **5.2 Centralized Logging**
Configure log forwarding from all security components:

```yaml
# ansible/roles/logging/tasks/main.yml
- name: Configure Promtail for Security Onion
  template:
    src: promtail-security-onion.yml.j2
    dest: /etc/promtail/security-onion.yml
  notify: restart promtail

- name: Configure Promtail for OPNSense
  template:
    src: promtail-opnsense.yml.j2  
    dest: /etc/promtail/opnsense.yml
  notify: restart promtail
```

## **Phase 6: Deployment Automation**

### **6.1 Main Deployment Script**
Create a comprehensive deployment script combining all components:

```bash
#!/bin/bash
# deploy-homelab.sh

set -euo pipefail

echo "🏠 Starting Comprehensive Homelab Deployment"

# Phase 1: Base Infrastructure
echo "📡 Deploying network infrastructure..."
ansible-playbook -i inventory/prod.yml playbooks/01-network-infrastructure.yml

# Phase 2: Operating System
echo "🐧 Provisioning base systems..."
make metal

# Phase 3: Kubernetes Foundation  
echo "☸️ Bootstrapping Kubernetes cluster..."
make cluster

# Phase 4: Security Infrastructure
echo "🔒 Deploying security stack..."
ansible-playbook -i inventory/prod.yml playbooks/02-vault-deployment.yml
ansible-playbook -i inventory/prod.yml playbooks/03-authentik-deployment.yml  
ansible-playbook -i inventory/prod.yml playbooks/04-dns-server.yml
ansible-playbook -i inventory/prod.yml security-onion/seconion-distributed-cluster-playbook.yml

# Phase 5: Service Integration
echo "🔗 Configuring service integration..."
ansible-playbook -i inventory/prod.yml playbooks/05-sso-integration.yml
ansible-playbook -i inventory/prod.yml playbooks/06-vault-integration.yml

# Phase 6: GitOps Applications
echo "🚀 Deploying applications via GitOps..."
make apps

echo "✅ Homelab deployment complete!"
echo "🌐 Access your services at:"
echo "  - Homepage: https://homelab.${DOMAIN}"
echo "  - Authentik: https://auth.${DOMAIN}"  
echo "  - Grafana: https://grafana.${DOMAIN}"
echo "  - Security Onion: https://securityonion.${DOMAIN}"
echo "  - Vault: https://vault.${DOMAIN}"
```

### **6.2 Ansible Playbook Structure**

```yaml
# playbooks/main.yml
---
- name: "Phase 1: Network Infrastructure"
  import_playbook: 01-network-infrastructure.yml

- name: "Phase 2: Security Stack Foundation" 
  import_playbook: 02-security-foundation.yml

- name: "Phase 3: Identity and Secrets Management"
  import_playbook: 03-identity-secrets.yml

- name: "Phase 4: Monitoring and Alerting"
  import_playbook: 04-monitoring.yml

- name: "Phase 5: Application Deployment"
  import_playbook: 05-applications.yml
```

## **Phase 7: Service-Specific Configurations**

### **7.1 OPNSense Firewall Rules**

```yaml
# ansible/roles/opnsense/tasks/firewall-rules.yml
- name: Create security VLANs
  ansibleguy.opnsense.interface_vlan:
    name: "{{ item.name }}"
    vlan: "{{ item.id }}"
    interface: "{{ item.parent }}"
    description: "{{ item.description }}"
  loop:
    - name: "SECURITY"
      id: 20
      parent: "lan"
      description: "Security Onion monitoring"
    - name: "SERVICES" 
      id: 30
      parent: "lan"
      description: "Application services"

- name: Configure firewall rules
  ansibleguy.opnsense.rule:
    description: "{{ item.description }}"
    interface: "{{ item.interface }}"
    source: "{{ item.source }}"
    destination: "{{ item.destination }}"
    protocol: "{{ item.protocol }}"
    destination_port: "{{ item.port }}"
    action: "{{ item.action }}"
  loop:
    - description: "Allow Security Onion management"
      interface: "SECURITY"
      source: "10.0.10.0/24"
      destination: "10.0.20.0/24"
      protocol: "tcp"
      port: "443,22"
      action: "pass"
```

### **7.2 HashiCorp Vault Policies**

```yaml
# ansible/roles/vault/templates/policies/homelab-services.hcl.j2
# Policy for homelab services
path "homelab/data/authentik/*" {
  capabilities = ["read"]
}

path "homelab/data/grafana/*" {
  capabilities = ["read"]
}

path "homelab/data/dns/*" {
  capabilities = ["read"]
}

# PKI for internal certificates
path "pki/issue/homelab-servers" {
  capabilities = ["create", "update"]
}
```

### **7.3 Authentik SSO Configuration**

```yaml
# cluster/apps/authentik/providers.yaml
apiVersion: v1
kind: Secret
metadata:
  name: authentik-oidc-secrets
stringData:
  grafana-client-secret: "{{ vault_grafana_oidc_secret }}"
  gitea-client-secret: "{{ vault_gitea_oidc_secret }}"
  security-onion-client-secret: "{{ vault_security_onion_oidc_secret }}"
```

### **7.4 Security Onion Integration**

```yaml
# ansible/roles/security-onion/tasks/integration.yml
- name: Configure OIDC authentication
  lineinfile:
    path: /opt/so/conf/so/soc.conf
    regexp: '^OIDC_ENABLED='
    line: 'OIDC_ENABLED=true'

- name: Set OIDC provider details
  blockinfile:
    path: /opt/so/conf/so/soc.conf
    block: |
      OIDC_PROVIDER_URL=https://auth.{{ domain }}
      OIDC_CLIENT_ID={{ security_onion_oidc_client_id }}
      OIDC_CLIENT_SECRET={{ security_onion_oidc_client_secret }}
```

### **7.5 Technitium DNS Configuration**

```yaml
# ansible/roles/technitium/tasks/main.yml
- name: Configure DNS security policies
  uri:
    url: "http://{{ ansible_host }}:5380/api/settings/set"
    method: POST
    body_form:
      token: "{{ technitium_api_token }}"
      dnsServerDomain: "{{ domain }}"
      enableBlocking: "true"
      allowTxtBlockingReport: "true"
      blockListUrls: |
        https://someonewhocares.org/hosts/zero/hosts
        https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts
```

## **Phase 8: GitOps Application Management**

### **8.1 ArgoCD Application of Applications**

```yaml
# cluster/bootstrap/root-app.yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: homelab-security-stack
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://git.{{ domain }}/ops/homelab
    path: cluster/apps
    targetRevision: HEAD
  destination:
    server: https://kubernetes.default.svc
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

### **8.2 Monitoring Stack**

```yaml
# cluster/apps/monitoring/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

resources:
  - prometheus
  - grafana  
  - loki
  - security-onion-exporter
  - vault-exporter

configMapGenerator:
  - name: grafana-dashboards
    files:
      - security-overview.json
      - network-monitoring.json
      - vault-metrics.json
```

## **Phase 9: Backup and Disaster Recovery**

### **9.1 Automated Backup Strategy**

```yaml
# ansible/roles/backup/tasks/main.yml
- name: Configure Vault backup
  cron:
    name: "Vault snapshot backup"
    minute: "0"
    hour: "2"
    job: |
      vault operator raft snapshot save /backup/vault-$(date +%Y%m%d).snapshot &&
      rclone copy /backup/ remote:homelab-backups/vault/

- name: Configure Security Onion data backup
  cron:
    name: "Security Onion backup"
    minute: "30"
    hour: "2"  
    job: |
      tar -czf /backup/security-onion-$(date +%Y%m%d).tar.gz /nsm &&
      rclone copy /backup/ remote:homelab-backups/security-onion/
```

## **Phase 10: Security Hardening**

### **10.1 System Security**

```yaml
# ansible/roles/security-hardening/tasks/main.yml
- name: Configure fail2ban
  copy:
    dest: /etc/fail2ban/jail.local
    content: |
      [DEFAULT]
      bantime = 86400
      findtime = 3600
      maxretry = 3
      
      [sshd]
      enabled = true
      port = ssh
      filter = sshd
      logpath = /var/log/auth.log

- name: Configure UFW firewall
  community.general.ufw:
    rule: "{{ item.rule }}"
    port: "{{ item.port }}"
    proto: "{{ item.proto }}"
    from_ip: "{{ item.from_ip | default(omit) }}"
  loop:
    - rule: allow
      port: 22
      proto: tcp
      from_ip: "10.0.10.0/24"
    - rule: allow
      port: 6443
      proto: tcp
      from_ip: "10.0.0.0/8"
```

### **10.2 Kubernetes Security Policies**

```yaml
# cluster/security/pod-security-standards.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: security-services
  labels:
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/audit: restricted
    pod-security.kubernetes.io/warn: restricted
```

## **Deployment Commands**

### **Quick Start**
```bash
# 1. Clone and configure
git clone https://github.com/khuedoan/homelab.git my-security-homelab
cd my-security-homelab
make configure

# 2. Customize for security stack
# Edit inventory/prod.yml with your hardware details
# Configure group_vars/all.yml with your domain and credentials

# 3. Deploy everything
./scripts/deploy-security-homelab.sh

# 4. Verify deployment
make test
```

### **Individual Component Deployment**
```bash
# Deploy specific components
make opnsense          # Network infrastructure
make vault             # Secrets management  
make authentik         # Identity provider
make security-onion    # Network monitoring
make dns-security      # Secure DNS
make monitoring        # Observability stack
```

## **Post-Deployment Checklist**

### **Security Validation**
- [ ] Verify all services authenticate through Authentik
- [ ] Confirm Vault is properly sealed/unsealed automatically
- [ ] Test Security Onion alerting on test attack patterns
- [ ] Validate DNS filtering is blocking malicious domains
- [ ] Ensure all traffic is properly segmented by VLANs
- [ ] Verify backup automation is working
- [ ] Test disaster recovery procedures

### **Operational Readiness**
- [ ] Configure monitoring dashboards in Grafana
- [ ] Set up alerting rules for critical services
- [ ] Document access procedures and emergency contacts
- [ ] Test SSO integration across all services
- [ ] Validate certificate auto-renewal
- [ ] Configure log retention policies

## **Maintenance and Updates**

The system is designed for automated updates through GitOps:

1. **OS Updates**: Automated via Ansible cron jobs
2. **Application Updates**: Managed by Renovate bot via Git
3. **Security Updates**: Prioritized through monitoring alerts
4. **Backup Verification**: Weekly automated restore tests

## **Troubleshooting Resources**

- **OPNSense**: Check logs at System → Log Files → General
- **Security Onion**: Use `sudo so-status` for health checks
- **Vault**: Monitor via `vault status` and audit logs
- **Authentik**: Debug via admin interface at `/if/admin/`
- **Kubernetes**: Use `kubectl get events --sort-by='.lastTimestamp'`

## **Advanced Features**

Once the base system is operational, consider these enhancements:

- **Zero Trust Network**: Implement service mesh with mutual TLS
- **Advanced Threat Hunting**: Deploy custom Security Onion playbooks
- **Compliance Monitoring**: Add CIS benchmark scanning
- **External Integration**: Connect to SIEM or SOAR platforms
- **High Availability**: Implement multi-node clustering

This setup provides enterprise-grade security and automation capabilities suitable for learning, testing, and even small business production workloads.