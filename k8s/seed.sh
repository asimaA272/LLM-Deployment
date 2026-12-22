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
