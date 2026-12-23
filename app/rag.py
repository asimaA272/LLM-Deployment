import os
import requests
from prompt import build_prompt, REFUSAL

CHROMA_HOST = os.getenv("CHROMA_HOST")
CHROMA_PORT = int(os.getenv("CHROMA_PORT", "8000"))
LLM_URL = os.getenv("LLM_URL", "http://localhost:5001/invocations")
MAX_DIST = float(os.getenv("MAX_DISTANCE", "0.75"))
_emb = None


def embedder():
    global _emb
    if _emb is None:
        from sentence_transformers import SentenceTransformer
        _emb = SentenceTransformer("all-MiniLM-L6-v2")
    return _emb


def get_collection():
    import chromadb
    if CHROMA_HOST:
        client = chromadb.HttpClient(host=CHROMA_HOST, port=CHROMA_PORT)
    else:
        client = chromadb.PersistentClient(path="chroma_data")
    try:
        return client.get_or_create_collection(
            "realestate", configuration={"hnsw": {"space": "cosine"}})
    except Exception:
        return client.get_or_create_collection(
            "realestate", metadata={"hnsw:space": "cosine"})


def retrieve(question, k=3):
    vec = embedder().encode([question]).tolist()
    res = get_collection().query(query_embeddings=vec, n_results=k)
    return [(d, m["page"], dist) for d, m, dist in zip(
        res["documents"][0], res["metadatas"][0], res["distances"][0])]


def ask(question):
    hits = [h for h in retrieve(question) if h[2] <= MAX_DIST]
    if not hits:
        return REFUSAL, []
    context = "\n\n".join(f"[Page {p}] {t}" for t, p, _ in hits)
    body = {"dataframe_records": [{"prompt": build_prompt(context, question)}]}
    r = requests.post(LLM_URL, json=body, timeout=900)
    r.raise_for_status()
    answer = r.json()["predictions"][0]
    if "could not find this in the PDF" in answer:
        return REFUSAL, []
    return answer, sorted({p for _, p, _ in hits})
