FROM python:3.11-slim-bookworm
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DP_HOSTED=1
COPY backend/requirements.txt backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt
COPY backend/ backend/
RUN python -c "import backend.api"
USER 10001
CMD ["sh","-c","exec python -m uvicorn backend.api:app --host 0.0.0.0 --port ${PORT:-8000}"]
