import mlflow
import torch
from peft import PeftModel
from transformers import AutoModelForCausalLM, AutoTokenizer


class QwenLora(mlflow.pyfunc.PythonModel):
    def load_context(self, context):
        base = "Qwen/Qwen2.5-1.5B-Instruct"
        self.tok = AutoTokenizer.from_pretrained(base)
        model = AutoModelForCausalLM.from_pretrained(base, dtype=torch.float32)
        model = PeftModel.from_pretrained(model, context.artifacts["adapter"])
        self.model = model.merge_and_unload().eval()

    def predict(self, context, model_input, params=None):
        answers = []
        for prompt in model_input["prompt"]:
            text = self.tok.apply_chat_template(
                [{"role": "user", "content": prompt}],
                tokenize=False, add_generation_prompt=True)
            x = self.tok(text, return_tensors="pt", add_special_tokens=False)
            with torch.no_grad():
                y = self.model.generate(**x, max_new_tokens=150, do_sample=False)
            answers.append(self.tok.decode(
                y[0][x["input_ids"].shape[1]:], skip_special_tokens=True))
        return answers


mlflow.models.set_model(QwenLora())
