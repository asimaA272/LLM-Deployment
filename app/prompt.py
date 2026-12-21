REFUSAL = "I could not find this in the PDF, so I can't answer it."


def build_prompt(context, question):
    return (
        "Answer the question using ONLY the context below. "
        "Mention the page number like (Page 2). "
        f"If the answer is not in the context, reply exactly: {REFUSAL}\n\n"
        f"Context:\n{context}\n\nQuestion: {question}"
    )
