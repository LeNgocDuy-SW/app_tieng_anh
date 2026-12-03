import os
from pathlib import Path
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
try:
    from dotenv import load_dotenv
    # Explicit local settings take precedence over the developer tool's inherited
    # environment. An empty local key keeps realtime disabled until configured.
    load_dotenv(Path(__file__).resolve().parent / ".env", override=True)
except ImportError:
    pass

from backend.routers import pronunciation, chat, translate, curriculum, realtime, challenges

app = FastAPI(
    title="CapyLingo AI API",
    description="Backend API for CapyLingo Gamified AI English Learning App",
    version="1.0.0"
)

# Enable CORS for Flutter mobile/web
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(pronunciation.router, prefix="/api/v1")
app.include_router(chat.router, prefix="/api/v1")
app.include_router(translate.router, prefix="/api/v1")
app.include_router(curriculum.router, prefix="/api/v1")
app.include_router(realtime.router, prefix="/api/v1")
app.include_router(challenges.router, prefix="/api/v1")

@app.get("/")
def root():
    return {
        "app": "CapyLingo AI API",
        "status": "online",
        "mock_mode": os.getenv("USE_MOCK_AI", "true").lower() in ("true", "1", "yes")
    }

if __name__ == "__main__":
    import uvicorn
    port = int(os.getenv("PORT", 8010))
    host = os.getenv("HOST", "0.0.0.0")
    uvicorn.run("backend.main:app", host=host, port=port, reload=True)
