# Phase 3: Security Stack Implementation

## **3.1 HashiCorp Vault Deployment**

### **Install Vault via Helm**
```bash
# Add HashiCorp Helm repository
helm repo add hashicorp https://helm.releases.hashicorp.com
helm repo update

# Create Vault namespace
kubectl create namespace vault

# Install Vault with high availability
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
  ' \
  --set server.ha.raft.enabled=true \
  --set server.ha.raft.replicas=3 \
  --set server.ha.raft.config='
    ui = true
    listener "tcp" {
      tls_disable = 1
      address = "[::]:8200"
      cluster_address = "[::]:8201"
    }
    storage "raft" {
      path = "/vault/data"
      node_id = "vault-0"
      retry_join {
        leader_api_addr = "http://vault-0.vault-internal:8200"
      }
      retry_join {
        leader_api_addr = "http://vault-1.vault-internal:8200"
      }
      retry_join {
        leader_api_addr = "http://vault-2.vault-internal:8200"
      }
    }
    service_registration "kubernetes" {}
  ' \
  --set server.ha.raft.config.node_id="vault-0" \
  --set server.ha.raft.config.retry_join[0].leader_api_addr="http://vault-0.vault-internal:8200" \
  --set server.ha.raft.config.retry_join[1].leader_api_addr="http://vault-1.vault-internal:8200" \
  --set server.ha.raft.config.retry_join[2].leader_api_addr="http://vault-2.vault-internal:8200"

# Wait for Vault pods to be ready
kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=vault -n vault --timeout=300s
```

### **Initialize and Configure Vault**
```bash
# Port forward to Vault
kubectl port-forward -n vault svc/vault 8200:8200 &

# Initialize Vault
export VAULT_ADDR='http://localhost:8200'
vault operator init -key-shares=5 -key-threshold=3 -format=json > vault-keys.json

# Unseal Vault (run this 3 times with different keys)
vault operator unseal $(jq -r '.unseal_keys_b64[0]' vault-keys.json)
vault operator unseal $(jq -r '.unseal_keys_b64[1]' vault-keys.json)
vault operator unseal $(jq -r '.unseal_keys_b64[2]' vault-keys.json)

# Login with root token
vault login $(jq -r '.root_token' vault-keys.json)

# Enable KV secrets engine
vault secrets enable -path=homelab kv-v2

# Enable PKI secrets engine
vault secrets enable pki
vault secrets tune -max-lease-ttl=87600h pki

# Generate root CA
vault write pki/root/generate/internal \
  common_name="Homelab Root CA" \
  ttl=87600h \
  key_type=rsa \
  key_bits=4096

# Configure PKI URLs
vault write pki/config/urls \
  issuing_certificates="http://vault.homelab.local/v1/pki/ca" \
  crl_distribution_points="http://vault.homelab.local/v1/pki/crl"

# Create PKI role for homelab servers
vault write pki/roles/homelab-servers \
  allowed_domains="homelab.local" \
  allow_subdomains=true \
  max_ttl=8760h \
  key_type=rsa \
  key_bits=2048

# Create policies for homelab services
cat <<EOF | vault policy write homelab-services -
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

path "pki/issue/homelab-servers" {
  capabilities = ["create", "update"]
}
EOF

# Create Kubernetes auth method
vault auth enable kubernetes

# Configure Kubernetes auth
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc" \
  kubernetes_ca_cert=@/var/run/secrets/kubernetes.io/serviceaccount/ca.crt \
  token_reviewer_jwt=@/var/run/secrets/kubernetes.io/serviceaccount/token

# Create Kubernetes auth role
vault write auth/kubernetes/role/homelab-services \
  bound_service_account_names=default \
  bound_service_account_namespaces=security-services,identity-services \
  policies=homelab-services \
  ttl=1h
```

### **Store Initial Secrets**
```bash
# Store Authentik secrets
vault kv put homelab/authentik \
  secret_key=$(openssl rand -hex 32) \
  postgres_password=$(openssl rand -base64 32) \
  redis_password=$(openssl rand -base64 32)

# Store Grafana secrets
vault kv put homelab/grafana \
  admin_password=$(openssl rand -base64 32)

# Store DNS server secrets
vault kv put homelab/dns \
  api_token=$(openssl rand -hex 32)
```

## **3.2 Authentik Identity Provider**

### **Deploy Authentik via Helm**
```bash
# Add Authentik Helm repository
helm repo add authentik https://charts.goauthentik.io
helm repo update

# Create Authentik namespace
kubectl create namespace authentik

# Install Authentik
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
  --set ingress.hosts[0].host=auth.homelab.local \
  --set ingress.hosts[0].paths[0].path=/ \
  --set ingress.hosts[0].paths[0].pathType=Prefix \
  --set ingress.tls[0].secretName=authentik-tls \
  --set ingress.tls[0].hosts[0]=auth.homelab.local

# Wait for Authentik to be ready
kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=authentik -n authentik --timeout=300s
```

### **Configure Authentik OIDC**
```bash
# Port forward to Authentik
kubectl port-forward -n authentik svc/authentik 9000:9000 &

# Get Authentik admin password
kubectl get secret -n authentik authentik -o jsonpath="{.data.AUTHENTIK_BOOTSTRAP_PASSWORD}" | base64 -d

# Access Authentik UI at http://localhost:9000
# Login with admin and the password above

# Create OIDC provider for Grafana
# Go to Applications > Providers > Create
# Name: Grafana
# Type: OIDC Provider
# Client Type: Confidential
# Redirect URIs: https://grafana.homelab.local/login/generic_oauth

# Create OIDC provider for Security Onion
# Name: Security Onion
# Type: OIDC Provider
# Client Type: Confidential
# Redirect URIs: https://securityonion.homelab.local/oauth2/callback
```

## **3.3 Security Onion Deployment**

### **Deploy Security Onion VM**
```bash
# Connect to security-onion VM
ssh root@10.0.20.10

# Download Security Onion ISO
wget https://github.com/Security-Onion-Solutions/securityonion/releases/download/2.4.0/securityonion-2.4.0-20231218.iso

# Install Security Onion
# Follow the installation wizard:
# 1. Choose "Standalone" installation
# 2. Configure network settings
# 3. Set up admin user
# 4. Complete installation

# After installation, configure Security Onion
sudo so-setup

# Configure OIDC authentication
sudo so-allow
# Add OIDC configuration for Authentik integration
```

### **Configure Security Onion Integration**
```bash
# Create Security Onion service account
kubectl create serviceaccount security-onion -n security-services

# Create ConfigMap for Security Onion configuration
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: security-onion-config
  namespace: security-services
data:
  soc.conf: |
    OIDC_ENABLED=true
    OIDC_PROVIDER_URL=https://auth.homelab.local
    OIDC_CLIENT_ID=security-onion
    OIDC_CLIENT_SECRET=your-client-secret
EOF
```

## **3.4 Technitium DNS Server**

### **Deploy Technitium DNS**
```bash
# Connect to dns-server VM
ssh root@10.0.30.12

# Install Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sh get-docker.sh

# Run Technitium DNS
docker run -d \
  --name technitium-dns \
  --restart=unless-stopped \
  -p 53:53/udp \
  -p 53:53/tcp \
  -p 5380:5380 \
  -v technitium-dns:/etc/dns \
  technitium/dns-server

# Configure DNS server
# Access web interface at http://10.0.30.12:5380
# Default credentials: admin / admin

# Configure DNS zones
# Add homelab.local zone
# Configure reverse zones for all subnets
```

### **Configure DNS Security Features**
```bash
# Enable DNS blocking
curl -X POST http://10.0.30.12:5380/api/settings/set \
  -d "token=your-api-token" \
  -d "enableBlocking=true" \
  -d "allowTxtBlockingReport=true"

# Add block lists
curl -X POST http://10.0.30.12:5380/api/settings/set \
  -d "token=your-api-token" \
  -d "blockListUrls=https://someonewhocares.org/hosts/zero/hosts" \
  -d "blockListUrls=https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
```

## **3.5 OPNSense Firewall Setup**

### **Deploy OPNSense VM**
```bash
# Connect to opnsense-fw VM
ssh root@10.0.10.1

# Download OPNSense ISO
wget https://download.opnsense.org/releases/23.7/OPNsense-23.7-OpenSSL-dvd-amd64.iso.bz2
bunzip2 OPNsense-23.7-OpenSSL-dvd-amd64.iso.bz2

# Install OPNSense
# Follow installation wizard
# Configure interfaces:
# - WAN: Connected to external network
# - LAN: 10.0.10.0/24 (Management)
# - OPT1: 10.0.20.0/24 (Security)
# - OPT2: 10.0.30.0/24 (Services)
# - OPT3: 10.0.90.0/24 (DMZ)
```

### **Configure OPNSense Firewall Rules**
```bash
# Access OPNSense web interface at https://10.0.10.1
# Default credentials: root / opnsense

# Configure firewall rules:
# 1. Allow management access from trusted networks
# 2. Allow Security Onion monitoring traffic
# 3. Allow Kubernetes cluster communication
# 4. Block unnecessary traffic between zones
# 5. Enable IDS/IPS features
```

## **3.6 Service Integration**

### **Configure SSO Integration**
```bash
# Create OIDC configuration for all services
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Secret
metadata:
  name: oidc-secrets
  namespace: identity-services
stringData:
  grafana-client-secret: "your-grafana-client-secret"
  security-onion-client-secret: "your-security-onion-client-secret"
EOF
```

### **Configure Vault Integration**
```bash
# Create Vault injector annotations for pods
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: vault-integrated-app
  namespace: security-services
spec:
  template:
    metadata:
      annotations:
        vault.hashicorp.com/agent-inject: "true"
        vault.hashicorp.com/agent-inject-secret-config: "homelab/authentik"
        vault.hashicorp.com/role: "homelab-services"
    spec:
      serviceAccountName: vault-auth
      containers:
      - name: app
        image: nginx
EOF
```

## **3.7 Monitoring Integration**

### **Configure Security Monitoring**
```bash
# Create Security Onion dashboard in Grafana
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: security-onion-dashboard
  namespace: monitoring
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
EOF
```

### **Configure Log Forwarding**
```bash
# Install Promtail for log collection
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

helm install promtail grafana/promtail \
  --namespace monitoring \
  --set config.serverPort=9080 \
  --set config.clients[0].url=http://loki:3100/loki/api/v1/push

# Configure log forwarding from Security Onion
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: promtail-security-onion
  namespace: monitoring
data:
  promtail.yaml: |
    server:
      http_listen_port: 9080
      grpc_listen_port: 0
    positions:
      filename: /tmp/positions.yaml
    clients:
      - url: http://loki:3100/loki/api/v1/push
    scrape_configs:
      - job_name: security-onion
        static_configs:
          - targets:
              - localhost
            labels:
              job: security-onion
              __path__: /var/log/suricata/*.log
        pipeline_stages:
          - regex:
              expression: '^(?P<timestamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) (?P<message>.*)$'
          - labels:
              timestamp:
EOF
```

## **3.8 Verification and Testing**

### **Test Security Stack**
```bash
# Test Vault functionality
vault status
vault kv get homelab/authentik

# Test Authentik SSO
# Access https://auth.homelab.local
# Verify OIDC providers are configured

# Test Security Onion
# Access Security Onion web interface
# Verify alerts and monitoring are working

# Test DNS security
# Query blocked domains
nslookup ads.example.com 10.0.30.12

# Test firewall rules
# Verify traffic is properly segmented
```

### **Security Validation Checklist**
- [ ] Vault is properly sealed/unsealed
- [ ] Authentik SSO is working for all services
- [ ] Security Onion is detecting threats
- [ ] DNS filtering is blocking malicious domains
- [ ] Firewall rules are properly configured
- [ ] All services are using secrets from Vault
- [ ] Monitoring and alerting are functional

## **Next Steps**
After completing Phase 3:
1. Verify all security components are operational
2. Test SSO integration across services
3. Proceed to Phase 4: Service Integration and Security
4. Configure advanced security policies and monitoring
