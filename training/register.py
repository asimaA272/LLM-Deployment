import mlflow

mlflow.set_tracking_uri("http://localhost:5000")
mlflow.set_experiment("qwen-lora-finetune")

with mlflow.start_run(run_name="register-model"):
    mlflow.pyfunc.log_model(
        name="model",
        python_model="training/qwen_model.py",
        artifacts={"adapter": "models/qwen-lora"},
        registered_model_name="qwen-realestate",
        pip_requirements=["mlflow", "torch", "transformers", "peft"],
    )
