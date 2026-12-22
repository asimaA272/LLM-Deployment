#!/usr/bin/env bash
# Run from the project root with the venv active:  bash setup.sh
set -euo pipefail
[ -f app/app.py ] || { echo "Run this inside ~/LLM-Deployment"; exit 1; }

ver() { python -c "from importlib.metadata import version as v; print(v('$1'))"; }
MLFLOW_VERSION=$(ver mlflow)
PEFT_VERSION=$(ver peft)
mkdir -p docker jenkins k8s monitoring mlflow

cat > docker/Dockerfile.app <<'EOF'
FROM python:3.12-slim
WORKDIR /srv
COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
RUN python -c "from sentence_transformers import SentenceTransformer as S; S('all-MiniLM-L6-v2')"
COPY app app
COPY data data
COPY tests tests
EXPOSE 8501 8001
CMD ["sh", "-c", "until python app/ingest.py; do sleep 5; done; exec streamlit run app/app.py --server.address=0.0.0.0 --server.port=8501"]
EOF

cat > docker/Dockerfile.mlflow <<EOF
FROM python:3.12-slim
RUN pip install --no-cache-dir torch==2.16.0 --index-url https://download.pytorch.org/whl/cpu
RUN pip install --no-cache-dir mlflow==$MLFLOW_VERSION transformers==5.27.1 peft==$PEFT_VERSION
EXPOSE 5000 5001
CMD ["mlflow", "server", "--host", "0.0.0.0", "--port", "5000", "--backend-store-uri", "sqlite:////data/mlflow.db", "--artifacts-destination", "/data/artifacts", "--serve-artifacts", "--allowed-hosts", "*", "--workers", "1"]
EOF

[ -f .env ] || echo "GRAFANA_PASSWORD=$(python -c 'import secrets; print(secrets.token_urlsafe(12))')" > .env

cat > docker-compose.yml <<'EOF'
services:
  mlflow:
    build: {context: ., dockerfile: docker/Dockerfile.mlflow}
    image: llm-mlflow:latest
    volumes: ["./mlflow:/data"]
    ports: ["127.0.0.1:5000:5000"]
    healthcheck:
      test: ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:5000/health')"]
      interval: 10s
      retries: 30
  model:
    image: llm-mlflow:latest
    command: mlflow models serve -m models:/qwen-realestate/latest -h 0.0.0.0 -p 5001 --env-manager local
    environment:
      MLFLOW_TRACKING_URI: http://mlflow:5000
      MLFLOW_SCORING_SERVER_REQUEST_TIMEOUT: "900"
    volumes: ["${HOME}/.cache/huggingface:/root/.cache/huggingface"]
    ports: ["127.0.0.1:5001:5001"]
    depends_on:
      mlflow: {condition: service_healthy}
    restart: unless-stopped
  chroma:
    image: chromadb/chroma:1.5.9
    volumes: ["chroma:/data"]
  app:
    build: {context: ., dockerfile: docker/Dockerfile.app}
    image: llm-app:latest
    environment:
      CHROMA_HOST: chroma
      LLM_URL: http://model:5001/invocations
      MLFLOW_URL: http://mlflow:5000
    ports: ["127.0.0.1:8501:8501"]
    depends_on: [chroma, model]
  prometheus:
    image: prom/prometheus:latest
    volumes: ["./monitoring/prometheus.yml:/etc/prometheus/prometheus.yml:ro"]
    ports: ["127.0.0.1:9090:9090"]
  grafana:
    image: grafana/grafana:latest
    environment:
      GF_SECURITY_ADMIN_PASSWORD: ${GRAFANA_PASSWORD}
    volumes:
      - ./monitoring/datasource.yml:/etc/grafana/provisioning/datasources/datasource.yml:ro
      - ./monitoring/dashboards.yml:/etc/grafana/provisioning/dashboards/dashboards.yml:ro
      - ./monitoring/dashboard.json:/var/lib/grafana/dashboards/dashboard.json:ro
    ports: ["127.0.0.1:3000:3000"]
volumes:
  chroma:
EOF

cat > monitoring/prometheus.yml <<'EOF'
global:
  scrape_interval: 15s
scrape_configs:
  - job_name: rag-app
    static_configs:
      - targets: ["app:8001"]
EOF

cat > monitoring/datasource.yml <<'EOF'
apiVersion: 1
datasources:
  - name: Prometheus
    uid: prom
    type: prometheus
    access: proxy
    url: http://prometheus:9090
    isDefault: true
EOF

cat > monitoring/dashboards.yml <<'EOF'
apiVersion: 1
providers:
  - name: default
    type: file
    options:
      path: /var/lib/grafana/dashboards
EOF

python - <<'EOF'
import json
ds = {"type": "prometheus", "uid": "prom"}
items = [
    ("Model server up", "stat", "llm_service_up"),
    ("MLflow up", "stat", "mlflow_up"),
    ("App up", "stat", 'up{job="rag-app"}'),
    ("Requests by outcome", "timeseries", "sum by (outcome) (rag_requests_total)"),
    ("Average latency (s)", "timeseries", "rate(rag_latency_seconds_sum[5m]) / rate(rag_latency_seconds_count[5m])"),
    ("p95 latency (s)", "timeseries", "histogram_quantile(0.95, sum by (le) (rate(rag_latency_seconds_bucket[5m])))"),
]
panels = [{"id": i + 1, "title": t, "type": k, "datasource": ds,
           "gridPos": {"x": (i % 3) * 8, "y": (i // 3) * 8, "w": 8, "h": 8},
           "targets": [{"refId": "A", "expr": e, "datasource": ds}]}
          for i, (t, k, e) in enumerate(items)]
json.dump({"title": "LLM RAG Monitoring", "uid": "llm-rag", "refresh": "15s",
           "time": {"from": "now-1h", "to": "now"}, "panels": panels},
          open("monitoring/dashboard.json", "w"), indent=2)
EOF

# ---------- Kubernetes ----------
python - <<'EOF'
def deploy(name, image, port, extra="", pod="", pull="IfNotPresent"):
    return f"""apiVersion: apps/v1
kind: Deployment
metadata:
  name: {name}
spec:
  replicas: 1
  strategy: {{type: Recreate}}
  selector:
    matchLabels: {{app: {name}}}
  template:
    metadata:
      labels: {{app: {name}}}
    spec:
      enableServiceLinks: false
      containers:
        - name: {name}
          image: {image}
          imagePullPolicy: {pull}
          ports: [{{containerPort: {port}}}]
{extra}{pod}"""

def service(name, ports, kind="ClusterIP"):
    p = "".join(f"\n    - {{name: p{x}, port: {x}, targetPort: {x}}}" for x in ports)
    return f"""---
apiVersion: v1
kind: Service
metadata:
  name: {name}
spec:
  type: {kind}
  selector: {{app: {name}}}
  ports:{p}
"""

def pvc(name, size):
    return f"""---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: {name}
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests: {{storage: {size}}}
"""

def mount(vol, path):
    return f"          volumeMounts: [{{name: {vol}, mountPath: {path}}}]\n"

def claim(vol, name):
    return f"      volumes: [{{name: {vol}, persistentVolumeClaim: {{claimName: {name}}}}}]\n"

def write(f, text):
    open("k8s/" + f, "w").write(text)

write("configmap.yaml", """apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
data:
  CHROMA_HOST: chroma
  CHROMA_PORT: "8000"
  LLM_URL: http://model:5001/invocations
  MLFLOW_URL: http://mlflow:5000
""")
write("mlflow.yaml", deploy("mlflow", "llm-mlflow:latest", 5000,
      mount("data", "/data"), claim("data", "mlflow-data"))
      + service("mlflow", [5000]) + pvc("mlflow-data", "5Gi"))
model_extra = """          command: ["mlflow", "models", "serve", "-m", "models:/qwen-realestate/latest", "-h", "0.0.0.0", "-p", "5001", "--env-manager", "local"]
          env:
            - {name: MLFLOW_TRACKING_URI, value: "http://mlflow:5000"}
            - {name: MLFLOW_SCORING_SERVER_REQUEST_TIMEOUT, value: "900"}
          readinessProbe:
            httpGet: {path: /ping, port: 5001}
            periodSeconds: 15
""" + mount("hf", "/root/.cache/huggingface")
write("model.yaml", deploy("model", "llm-mlflow:latest", 5001, model_extra,
      claim("hf", "hf-cache")) + service("model", [5001]) + pvc("hf-cache", "10Gi"))
write("chroma.yaml", deploy("chroma", "chromadb/chroma:1.5.9", 8000,
      mount("data", "/data"), claim("data", "chroma-data"))
      + service("chroma", [8000]) + pvc("chroma-data", "1Gi"))
write("app.yaml", deploy("app", "llm-app:latest", 8501,
      "          envFrom: [{configMapRef: {name: app-config}}]\n")
      + service("app", [8501, 8001], "NodePort"))
write("prometheus.yaml", deploy("prometheus", "prom/prometheus:latest", 9090,
      mount("cfg", "/etc/prometheus"),
      "      volumes: [{name: cfg, configMap: {name: prometheus-config}}]\n")
      + service("prometheus", [9090]))
graf = """          env:
            - name: GF_SECURITY_ADMIN_PASSWORD
              valueFrom: {secretKeyRef: {name: grafana-secret, key: password}}
          volumeMounts:
            - {name: ds, mountPath: /etc/grafana/provisioning/datasources}
            - {name: prov, mountPath: /etc/grafana/provisioning/dashboards}
            - {name: dash, mountPath: /var/lib/grafana/dashboards}
"""
vols = """      volumes:
        - {name: ds, configMap: {name: grafana-datasource}}
        - {name: prov, configMap: {name: grafana-provider}}
        - {name: dash, configMap: {name: grafana-dashboard}}
"""
write("grafana.yaml", deploy("grafana", "grafana/grafana:latest", 3000, graf, vols)
      + service("grafana", [3000], "NodePort"))
EOF

cat > k8s/deploy.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
P=llm
K="kubectl --context $P"
minikube status -p $P >/dev/null 2>&1 || minikube start -p $P --driver=docker --cpus=4 --memory=8500m
for img in llm-app:latest llm-mlflow:latest; do minikube -p $P image load --overwrite=true "$img"; done
cm() { n=$1; shift; $K create configmap "$n" "$@" --dry-run=client -o yaml | $K apply -f -; }
cm prometheus-config --from-file=monitoring/prometheus.yml
cm grafana-datasource --from-file=monitoring/datasource.yml
cm grafana-provider --from-file=monitoring/dashboards.yml
cm grafana-dashboard --from-file=monitoring/dashboard.json
$K get secret grafana-secret >/dev/null 2>&1 || \
  $K create secret generic grafana-secret --from-literal=password="$(openssl rand -base64 12)"
$K apply -f k8s/
$K rollout restart deployment/app
$K get pods
EOF

cat > k8s/seed.sh <<'EOF'
#!/usr/bin/env bash
# Run once: copies the local MLflow registry and artifacts into the cluster.
set -euo pipefail
cd "$(dirname "$0")/.."
K="kubectl --context llm"
$K rollout status deployment/mlflow --timeout=600s
POD=$($K get pod -l app=mlflow -o jsonpath='{.items[0].metadata.name}')
$K cp mlflow/. "$POD:/data"
$K rollout restart deployment/mlflow
$K rollout status deployment/mlflow --timeout=600s
$K rollout restart deployment/model
EOF

# ---------- Jenkins ----------
cat > jenkins/Jenkinsfile <<'EOF'
pipeline {
    agent any
    environment {
        REGISTRY = 'localhost:5005'
    }
    stages {
        stage('Checkout') {
            steps { checkout scm }
        }
        stage('Build images') {
            steps {
                sh 'docker build -f docker/Dockerfile.app -t llm-app:latest .'
                sh 'docker build -f docker/Dockerfile.mlflow -t llm-mlflow:latest .'
            }
        }
        stage('Test') {
            steps {
                sh 'docker run --rm llm-app:latest sh -c "pip install -q pytest && python -m pytest -q tests"'
            }
        }
        stage('Push to local registry') {
            steps {
                sh '''
                  docker start registry || docker run -d --name registry -p 127.0.0.1:5005:5000 registry:2
                  for i in llm-app llm-mlflow; do
                    docker tag $i:latest $REGISTRY/$i:$BUILD_NUMBER
                    docker push $REGISTRY/$i:$BUILD_NUMBER
                  done
                '''
            }
        }
        stage('Deploy to Kubernetes') {
            steps { sh 'bash k8s/deploy.sh' }
        }
    }
}
EOF

cat > README.md <<'EOF'
# LLM-Deployment

Real estate PDF assistant: Streamlit, Sentence Transformers, ChromaDB and Qwen2.5-1.5B-Instruct
(LoRA fine-tuned), tracked, registered and served with MLflow.

## Run with Docker Compose
    docker compose up -d --build
App http://localhost:8501, MLflow :5000, Prometheus :9090, Grafana :3000 (password in `.env`).
The model must first be trained and registered:
    python training/make_dataset.py
    python training/train_lora.py
    python training/register.py

## Run on Minikube
    bash k8s/deploy.sh
    bash k8s/seed.sh     # first time only
    kubectl --context llm port-forward svc/app 8501:8501

## CI/CD
Pipeline script path: `jenkins/Jenkinsfile`.
EOF

grep -qx '.env' .gitignore || echo '.env' >> .gitignore
echo "Done: Docker, Compose, Kubernetes, Jenkins, monitoring and README files created."
