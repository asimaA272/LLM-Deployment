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
