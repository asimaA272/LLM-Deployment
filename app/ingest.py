import sys
from pypdf import PdfReader


def chunk_text(text, size=700, overlap=100):
    text = " ".join(text.split())
    if not text:
        return []
    out, i = [], 0
    while True:
        out.append(text[i:i + size])
        if i + size >= len(text):
            break
        i += size - overlap
    return out


def load_chunks(path):
    chunks = []
    for n, page in enumerate(PdfReader(path).pages, start=1):
        for c in chunk_text(page.extract_text() or ""):
            chunks.append((n, c))
    return chunks


def main():
    import rag
    path = sys.argv[1] if len(sys.argv) > 1 else "data/realestate.pdf"
    chunks = load_chunks(path)
    docs = [c for _, c in chunks]
    rag.get_collection().upsert(
        ids=[f"p{n}-c{i}" for i, (n, _) in enumerate(chunks)],
        embeddings=rag.embedder().encode(docs).tolist(),
        documents=docs,
        metadatas=[{"page": n} for n, _ in chunks],
    )
    print(f"Stored {len(chunks)} chunks from {path}")


if __name__ == "__main__":
    main()
