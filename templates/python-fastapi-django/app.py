from fastapi import FastAPI

app = FastAPI(title="Full-Stack Python FastAPI Starter")


@app.get("/")
def read_root():
    return {"message": "FastAPI is installed and ready!"}


@app.get("/health")
def health():
    return {"status": "ok"}
