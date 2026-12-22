import json
import os
import mlflow
import torch
from peft import LoraConfig, get_peft_model
from transformers import (AutoModelForCausalLM, AutoTokenizer,
                          DataCollatorForSeq2Seq, Trainer, TrainingArguments)

BASE = os.getenv("BASE_MODEL", "Qwen/Qwen2.5-1.5B-Instruct")
mlflow.set_tracking_uri(os.getenv("MLFLOW_TRACKING_URI", "http://localhost:5000"))
mlflow.set_experiment("qwen-lora-finetune")

tok = AutoTokenizer.from_pretrained(BASE)
model = AutoModelForCausalLM.from_pretrained(BASE, dtype=torch.float32)
cfg = LoraConfig(r=8, lora_alpha=16, lora_dropout=0.05,
                 target_modules=["q_proj", "v_proj"], task_type="CAUSAL_LM")
model = get_peft_model(model, cfg)
model.enable_input_require_grads()
model.print_trainable_parameters()

MAXLEN = 640


def encode(row):
    msgs = [{"role": "user", "content": row["prompt"]}]
    p = tok.apply_chat_template(msgs, tokenize=False, add_generation_prompt=True)
    p_ids = tok(p, add_special_tokens=False)["input_ids"]
    a_ids = tok(row["answer"] + tok.eos_token, add_special_tokens=False)["input_ids"]
    ids = (p_ids + a_ids)[:MAXLEN]
    labels = ([-100] * len(p_ids) + a_ids)[:MAXLEN]
    return {"input_ids": ids, "attention_mask": [1] * len(ids), "labels": labels}


rows = [json.loads(line) for line in open("training/train.jsonl")]
data = [encode(r) for r in rows]

EPOCHS, LR = 2, 2e-4
args = TrainingArguments(
    output_dir="models/trainer_out", per_device_train_batch_size=1,
    gradient_accumulation_steps=4, num_train_epochs=EPOCHS, learning_rate=LR,
    logging_steps=1, save_strategy="no", report_to="none",
    remove_unused_columns=False, use_cpu=True, gradient_checkpointing=True, max_steps=int(os.getenv("MAX_STEPS", "-1")))
collator = DataCollatorForSeq2Seq(tok, padding=True, label_pad_token_id=-100)
trainer = Trainer(model=model, args=args, train_dataset=data, data_collator=collator)

with mlflow.start_run(run_name="lora-qwen2.5-1.5b"):
    mlflow.log_params({"base_model": BASE, "lora_r": 8, "lora_alpha": 16,
                       "epochs": EPOCHS, "lr": LR, "train_rows": len(rows)})
    trainer.train()
    for h in trainer.state.log_history:
        if "loss" in h:
            mlflow.log_metric("train_loss", h["loss"], step=int(h["step"]))
    model.save_pretrained("models/qwen-lora")
    tok.save_pretrained("models/qwen-lora")
    mlflow.log_artifacts("models/qwen-lora", artifact_path="lora-adapter")
print("LoRA adapter saved in models/qwen-lora")
