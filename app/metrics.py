import os
import threading
import time
import requests
from prometheus_client import Counter, Histogram, Gauge, start_http_server

REQS = Counter("rag_requests_total", "Questions asked", ["outcome"])
LAT = Histogram("rag_latency_seconds", "End-to-end latency",
                buckets=(1, 5, 10, 20, 30, 60, 120, 300))
LLM_UP = Gauge("llm_service_up", "1 if the model server answers /ping")
MLFLOW_UP = Gauge("mlflow_up", "1 if the MLflow server is healthy")

_LLM = os.getenv("LLM_URL", "http://localhost:5001/invocations")
LLM_PING = _LLM.replace("/invocations", "/ping")
MLFLOW_HEALTH = os.getenv("MLFLOW_URL", "http://localhost:5000") + "/health"


def _ok(url):
    try:
        return 1 if requests.get(url, timeout=5).status_code == 200 else 0
    except Exception:
        return 0


def start(port=8001):
    start_http_server(port)

    def loop():
        while True:
            LLM_UP.set(_ok(LLM_PING))
            MLFLOW_UP.set(_ok(MLFLOW_HEALTH))
            time.sleep(15)

    threading.Thread(target=loop, daemon=True).start()
