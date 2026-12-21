import time
import streamlit as st
import metrics
import rag

st.set_page_config(page_title="Real Estate Assistant", page_icon="🏠")


@st.cache_resource
def init():
    metrics.start()
    return True


init()

st.title("🏠 Real Estate PDF Assistant")
q = st.text_input("Ask a question about the PDF")
if st.button("Ask") and q.strip():
    t0 = time.time()
    with st.spinner("Thinking... (CPU model, can take a minute)"):
        try:
            answer, pages = rag.ask(q)
        except Exception as e:
            metrics.REQS.labels("error").inc()
            st.error(f"Service error: {e}")
            st.stop()
    metrics.LAT.observe(time.time() - t0)
    metrics.REQS.labels("answered" if pages else "refused").inc()
    st.write(answer)
    if pages:
        st.caption("Sources: " + ", ".join(f"Page {p}" for p in pages))
