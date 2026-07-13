from __future__ import annotations

import os
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles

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


def _desktop_frontend_directory() -> Path | None:
    if os.getenv("LATTICESCRIBE_DESKTOP_MODE", "").lower() not in {
        "1",
        "true",
        "yes",
    }:
        return None
    configured = os.getenv("LATTICESCRIBE_FRONTEND_DIR")
    if not configured:
        raise RuntimeError("LATTICESCRIBE_FRONTEND_DIR is required in desktop mode.")
    directory = Path(configured).expanduser().resolve()
    if not (directory / "index.html").is_file():
        raise RuntimeError(f"Desktop frontend index is missing: {directory}")
    return directory


_desktop_frontend = _desktop_frontend_directory()
if _desktop_frontend is not None:
    assets_directory = _desktop_frontend / "assets"
    if assets_directory.is_dir():
        app.mount(
            "/assets",
            StaticFiles(directory=assets_directory),
            name="desktop-assets",
        )

    @app.get("/{requested_path:path}", include_in_schema=False)
    async def desktop_frontend(requested_path: str):
        """Serve built files and fall back to the React SPA in desktop mode."""
        if requested_path == "api" or requested_path.startswith("api/"):
            return JSONResponse({"detail": "Not Found"}, status_code=404)
        candidate = (_desktop_frontend / requested_path).resolve()
        if (
            candidate != _desktop_frontend
            and _desktop_frontend in candidate.parents
            and candidate.is_file()
        ):
            return FileResponse(candidate)
        return FileResponse(
            _desktop_frontend / "index.html",
            headers={"Cache-Control": "no-cache"},
        )
