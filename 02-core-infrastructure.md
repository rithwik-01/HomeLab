# Phase 2: Core Infrastructure Deployment

## **2.1 K3s Cluster Bootstrap**

### **Install K3s on Master Node**
```bash
# Connect to k3s-master VM
ssh root@10.0.30.20

# Install K3s server
curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="server" sh -s - \
  --token=SECRET123 \
  --flannel-backend=none \
  --disable-network-policy \
  --write-kubeconfig-mode=644 \
  --tls-san=10.0.30.20 \
  --node-ip=10.0.30.20

# Get node token for workers
sudo cat /var/lib/rancher/k3s/server/node-token

# Copy kubeconfig
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown $USER:$USER ~/.kube/config
```

### **Install K3s on Worker Node**
```bash
# Connect to k3s-worker VM
ssh root@10.0.30.21

# Install K3s agent
curl -sfL https://get.k3s.io | K3S_URL=https://10.0.30.20:6443 \
  K3S_TOKEN=SECRET123 sh -s - agent \
  --node-ip=10.0.30.21 \
  --flannel-backend=none
```

### **Verify Cluster Status**
```bash
# From master node
kubectl get nodes
kubectl get pods -A

# Expected output:
# NAME           STATUS   ROLES                  AGE   VERSION
# k3s-master     Ready    control-plane,master   5m    v1.28.5+k3s1
# k3s-worker     Ready    <none>                 3m    v1.28.5+k3s1
```

## **2.2 Install Cilium CNI**

### **Install Cilium for Advanced Networking**
```bash
# Install Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Add Cilium Helm repository
helm repo add cilium https://helm.cilium.io/
helm repo update

# Install Cilium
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

# Wait for Cilium to be ready
kubectl wait --for=condition=ready pod -l k8s-app=cilium -n kube-system --timeout=300s
```

## **2.3 Install ArgoCD for GitOps**

### **Install ArgoCD**
```bash
# Create namespace
kubectl create namespace argocd

# Install ArgoCD
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Wait for ArgoCD to be ready
kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=argocd-server -n argocd --timeout=300s

# Get initial admin password
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
```

### **Configure ArgoCD CLI**
```bash
# Install ArgoCD CLI
curl -sSL -o argocd-linux-amd64 https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
sudo install -m 555 argocd-linux-amd64 /usr/local/bin/argocd
rm argocd-linux-amd64

# Login to ArgoCD
argocd login 10.0.30.20:80 --username admin --password $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d) --insecure

# Change admin password
argocd account update-password
```

## **2.4 Install Cert-Manager**

### **Install Cert-Manager for SSL Certificates**
```bash
# Install cert-manager
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.0/cert-manager.yaml

# Wait for cert-manager to be ready
kubectl wait --for=condition=ready pod -l app.kubernetes.io/instance=cert-manager -n cert-manager --timeout=300s

# Create ClusterIssuer for Let's Encrypt
cat <<EOF | kubectl apply -f -
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: admin@homelab.local
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
    - http01:
        ingress:
          class: nginx
EOF
```

## **2.5 Install Monitoring Stack**

### **Install Prometheus and Grafana**
```bash
# Add Prometheus Helm repository
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

# Create monitoring namespace
kubectl create namespace monitoring

# Install Prometheus stack
helm install prometheus prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --set grafana.enabled=true \
  --set prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=false \
  --set prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues=false \
  --set prometheus.prometheusSpec.ruleSelectorNilUsesHelmValues=false

# Wait for monitoring stack to be ready
kubectl wait --for=condition=ready pod -l app=grafana -n monitoring --timeout=300s
```

### **Configure Grafana**
```bash
# Get Grafana admin password
kubectl get secret -n monitoring prometheus-grafana -o jsonpath="{.data.admin-password}" | base64 -d

# Port forward Grafana for access
kubectl port-forward -n monitoring svc/prometheus-grafana 3000:80 &
```

## **2.6 Install Ingress Controller**

### **Install NGINX Ingress Controller**
```bash
# Add NGINX ingress repository
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update

# Install NGINX ingress controller
helm install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx \
  --create-namespace \
  --set controller.service.type=NodePort \
  --set controller.service.nodePorts.http=30080 \
  --set controller.service.nodePorts.https=30443

# Wait for ingress controller to be ready
kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=ingress-nginx -n ingress-nginx --timeout=300s
```

## **2.7 Configure Storage**

### **Install Local Path Provisioner**
```bash
# Install local path provisioner
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/master/deploy/local-path-storage.yaml

# Set as default storage class
kubectl patch storageclass local-path -p '{"metadata": {"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
```

## **2.8 Create Application Namespaces**

### **Create Namespaces for Applications**
```bash
# Create namespaces for different application types
kubectl create namespace security-services
kubectl create namespace identity-services
kubectl create namespace monitoring-services
kubectl create namespace application-services

# Label namespaces for security policies
kubectl label namespace security-services security-zone=high
kubectl label namespace identity-services security-zone=high
kubectl label namespace monitoring-services security-zone=medium
kubectl label namespace application-services security-zone=low
```

## **2.9 Configure Network Policies**

### **Create Default Network Policies**
```bash
# Create default deny all policy
cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-all
  namespace: security-services
spec:
  podSelector: {}
  policyTypes:
  - Ingress
  - Egress
EOF

# Create allow DNS policy
cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-dns
  namespace: security-services
spec:
  podSelector: {}
  policyTypes:
  - Egress
  egress:
  - to: []
    ports:
    - protocol: UDP
      port: 53
    - protocol: TCP
      port: 53
EOF
```

## **2.10 Verification and Testing**

### **Test Cluster Functionality**
```bash
# Test basic functionality
kubectl run test-pod --image=nginx --port=80
kubectl wait --for=condition=ready pod test-pod --timeout=60s
kubectl get pod test-pod

# Test networking
kubectl exec test-pod -- curl -I http://kubernetes.default.svc

# Test storage
kubectl apply -f - <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: test-pvc
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
EOF

kubectl wait --for=condition=bound pvc test-pvc --timeout=60s
kubectl get pvc test-pvc

# Cleanup test resources
kubectl delete pod test-pod
kubectl delete pvc test-pvc
```

### **Check All Components**
```bash
# Check all pods are running
kubectl get pods -A

# Check services
kubectl get svc -A

# Check ingress
kubectl get ingress -A

# Check storage classes
kubectl get storageclass

# Check network policies
kubectl get networkpolicy -A
```

## **2.11 Create Bootstrap Application**

### **Create Root Application for GitOps**
```bash
# Create bootstrap application
cat <<EOF | kubectl apply -f -
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: homelab-bootstrap
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/your-username/homelab-gitops
    targetRevision: HEAD
    path: cluster/bootstrap
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
    - CreateNamespace=true
EOF
```

## **Next Steps**
After completing Phase 2:
1. Verify all Kubernetes components are running
2. Test basic cluster functionality
3. Proceed to Phase 3: Security Stack Implementation
4. Deploy HashiCorp Vault, Authentik, and Security Onion
