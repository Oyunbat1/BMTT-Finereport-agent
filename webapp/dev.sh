#!/bin/bash
# Next.js-ийн `npm run dev`-тэй адил: код өөрчлөгдөхөд автоматаар дахин ачаална.
# Ажиллуулах: ./webapp/dev.sh  →  http://localhost:8000
cd "$(dirname "$0")/.." || exit 1
[ -d webapp/.venv ] || { python3.14 -m venv webapp/.venv && webapp/.venv/bin/pip install -q -r webapp/requirements.txt; }
exec webapp/.venv/bin/uvicorn app:app --app-dir webapp --port "${PORT:-8000}" --reload --reload-dir webapp --reload-dir scripts
