import sys
import json
import random
sys.path.insert(0, "app")
from ingest import load_chunks
from prompt import build_prompt, REFUSAL

OFF_TOPIC = [
    "Who won the last cricket world cup?",
    "How do I bake a chocolate cake?",
    "What is the capital of France?",
    "Explain how neural networks work.",
    "What is the weather today?",
    "Write a poem about the sea.",
    "How do I fix a flat bicycle tyre?",
    "Who is the president of the USA?",
    "How many moons does Jupiter have?",
    "What is the best programming language?",
]
random.seed(42)
rows = []

for n, chunk in load_chunks("data/realestate.pdf"):
    sents = [s.strip().rstrip(".") for s in chunk.split(". ") if s.strip()]
    ctx = f"[Page {n}] {chunk}"
    for s in sents[:3]:
        topic = " ".join(s.split()[:6])
        q = f"What does the document say about: {topic}?"
        a = f"According to the document (Page {n}): {s}."
        rows.append({"prompt": build_prompt(ctx, q), "answer": a})
    for _ in range(3):
        q = random.choice(OFF_TOPIC)
        rows.append({"prompt": build_prompt(ctx, q), "answer": REFUSAL})

with open("training/train.jsonl", "w") as f:
    for r in rows:
        f.write(json.dumps(r) + "\n")
print(len(rows), "training rows written")
