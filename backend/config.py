"""Server-only settings. DP_DB explicitly selects local SQLite, including in pytest."""

from pathlib import Path
import os
from dotenv import dotenv_values

ROOT = Path(__file__).resolve().parent.parent
local = bool(os.getenv("DP_DB"))
settings = (
    {}
    if local
    else {**dotenv_values(ROOT / ".env"), **dotenv_values(ROOT / ".env.local")}
)


def setting(name, default=""):
    return os.environ.get(name, settings.get(name)) or default


DATABASE_URL = "" if local else setting("DATABASE_URL")
GEMINI_KEY = "" if local else setting("GEMINI_API_KEY")
