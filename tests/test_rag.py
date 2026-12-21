import sys
sys.path.insert(0, "app")
import prompt
from ingest import chunk_text


def test_chunking_overlap():
    chunks = chunk_text("word " * 500, size=700, overlap=100)
    assert len(chunks) >= 3 and all(len(c) <= 700 for c in chunks)


def test_empty_text():
    assert chunk_text("   ") == []


def test_prompt_contains_parts():
    p = prompt.build_prompt("ctx", "What is rent?")
    assert "ctx" in p and "What is rent?" in p and prompt.REFUSAL in p


def test_refusal_when_nothing_relevant(monkeypatch):
    import rag
    monkeypatch.setattr(rag, "retrieve", lambda q, k=3: [("x", 1, 0.99)])
    answer, pages = rag.ask("Who won the cricket world cup?")
    assert answer == prompt.REFUSAL and pages == []
