#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
P=llm
K="kubectl --context $P"
minikube status -p $P >/dev/null 2>&1 || minikube start -p $P --driver=docker --cpus=4 --memory=10g
for img in llm-app:latest llm-mlflow:latest chromadb/chroma:1.5.9 prom/prometheus:latest grafana/grafana:latest; do minikube -p $P image load --overwrite=true "$img"; done
cm() { n=$1; shift; $K create configmap "$n" "$@" --dry-run=client -o yaml | $K apply -f -; }
cm prometheus-config --from-file=monitoring/prometheus.yml
cm grafana-datasource --from-file=monitoring/datasource.yml
cm grafana-provider --from-file=monitoring/dashboards.yml
cm grafana-dashboard --from-file=monitoring/dashboard.json
$K get secret grafana-secret >/dev/null 2>&1 || \
  $K create secret generic grafana-secret --from-literal=password="$(openssl rand -base64 12)"
$K apply -f k8s/
$K rollout restart deployment/app
$K rollout status deployment/model --timeout=900s
$K get pods
