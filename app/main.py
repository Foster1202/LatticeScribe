from __future__ import annotations

import os

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.endpoints import router as api_router


app = FastAPI(
    title="LatticeScribe API",
    description="Privacy-focused local audio/video transcription backend for LatticeScribe.",
    version="0.1.0",
)

_cors_origins = [
    origin.strip()
    for origin in os.getenv("TRANSCRIPTION_CORS_ORIGINS", "*").split(",")
    if origin.strip()
]
if not _cors_origins:
    _cors_origins = ["*"]

app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    allow_credentials="*" not in _cors_origins,
    allow_methods=["*"],
    allow_headers=["*"],
)
app.include_router(api_router)


@app.get("/health", tags=["health"])
async def health_check() -> dict[str, str]:
    """Return a lightweight process health signal."""
    return {"status": "ok"}
