#!/bin/zsh
cd "$(dirname "$0")" || exit 1
export DP_DB="${DP_DB:-dispatch.db}"
address=$(/usr/sbin/ipconfig getifaddr en0)
if [[ -z "$address" ]]; then
  echo "Connect the Mac to Wi-Fi first."
  exit 1
fi
if [[ "${DP_ADAPTER:-ollama}" != test ]]; then
  model="${DP_MODEL:-qwen3:0.6b}"
  ollama_ready() {
    /usr/bin/curl -fs --max-time 2 http://127.0.0.1:11434/api/tags >/dev/null
  }
  if ! ollama_ready; then
    echo "Starting Ollama for local recovery..."
    /usr/bin/open -g -a Ollama
    for attempt in {1..30}; do
      ollama_ready && break
      sleep 1
    done
  fi
  if ! ollama_ready; then
    echo "Ollama is offline. Open Ollama and tap Retry model in each blocked case."
  elif ! /usr/bin/curl -fs --max-time 4 http://127.0.0.1:11434/api/tags | /usr/bin/grep -Fq '"'"$model"'"'; then
    echo "Missing local model. Run ollama pull $model and retry the case."
  else
    echo "Ollama is ready with $model."
  fi
fi
echo "DispatchPatch phone server at http://$address:8000"
echo "Use the same trusted Wi-Fi on the phone. Leave this window open. Press Ctrl+C to stop."
exec .venv/bin/python -m uvicorn backend.api:app --host "$address" --port 8000
