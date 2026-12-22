FROM python:3.12-slim
ENV PIP_DEFAULT_TIMEOUT=1000 PIP_RETRIES=20 PIP_RESUME_RETRIES=50
WORKDIR /srv
COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
RUN python -c "from sentence_transformers import SentenceTransformer as S; S('all-MiniLM-L6-v2')"
COPY app app
COPY data data
COPY tests tests
EXPOSE 8501 8001
CMD ["sh", "-c", "until python app/ingest.py; do sleep 5; done; exec streamlit run app/app.py --server.address=0.0.0.0 --server.port=8501"]
