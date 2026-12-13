#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="${ROOT_DIR}/godot_project"
WEB_BUILD_DIR="${ROOT_DIR}/build/web"

WS_PORT=9090
HTTP_PORT=8080
SPAWN_CLIENTS=0
SIM_LATENCY_MS=0

usage() {
  cat <<USAGE_EOF
Uso: $(basename "$0") [opciones]

Opciones:
  --ws-port <puerto>        Puerto WebSocket del servidor headless (default: 9090)
  --http-port <puerto>      Puerto HTTP para servir build/web/ (default: 8080)
  --spawn-clients <N>       Numero de clientes nativos Godot a lanzar (default: 0)
  --sim-latency-ms <ms>     Latencia RTT inicial para clientes nativos (default: 0)
  -h, --help                Muestra esta ayuda
USAGE_EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ws-port) WS_PORT="$2"; shift 2 ;;
    --ws-port=*) WS_PORT="${1#*=}"; shift ;;
    --http-port) HTTP_PORT="$2"; shift 2 ;;
    --http-port=*) HTTP_PORT="${1#*=}"; shift ;;
    --spawn-clients) SPAWN_CLIENTS="$2"; shift 2 ;;
    --spawn-clients=*) SPAWN_CLIENTS="${1#*=}"; shift ;;
    --sim-latency-ms) SIM_LATENCY_MS="$2"; shift 2 ;;
    --sim-latency-ms=*) SIM_LATENCY_MS="${1#*=}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Opcion desconocida: $1" >&2; usage; exit 1 ;;
  esac
done

if ! command -v godot >/dev/null 2>&1; then
  echo "[ERROR] No se encontro 'godot' en PATH." >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "[ERROR] No se encontro 'python3' en PATH." >&2
  exit 1
fi

if [[ "${FORCE_EXPORT:-0}" == "1" || ! -f "${WEB_BUILD_DIR}/index.html" || ! -f "${WEB_BUILD_DIR}/index.wasm" ]]; then
  echo "[DEMO1] Exportando build WebGL 2.0 / WASM..."
  mkdir -p "${WEB_BUILD_DIR}"
  godot --headless --path "${PROJECT_DIR}" --export-release "Web" ../build/web/index.html
fi

PIDS=()
cleanup() {
  trap - INT TERM EXIT
  echo ""
  echo "[DEMO1] Deteniendo procesos..."
  for pid in "${PIDS[@]:-}"; do
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  wait 2>/dev/null || true
  echo "[DEMO1] Todos los procesos detenidos limpiamente."
}
trap cleanup INT TERM EXIT

echo "[DEMO1] Iniciando servidor dedicado headless en puerto ${WS_PORT} (30 Hz)..."
godot --headless --path "${PROJECT_DIR}" -- --server --host=0.0.0.0 --port="${WS_PORT}" &
SERVER_PID=$!
PIDS+=("${SERVER_PID}")
sleep 1

if ! kill -0 "${SERVER_PID}" 2>/dev/null; then
  echo "[ERROR] El servidor headless fallo al iniciar." >&2
  exit 1
fi

echo "[DEMO1] Iniciando servidor HTTP Python 3 para build/web/ en http://127.0.0.1:${HTTP_PORT} ..."
python3 - "${WEB_BUILD_DIR}" "${HTTP_PORT}" <<'PY' &
import functools
import http.server
import socketserver
import sys

directory = sys.argv[1]
port = int(sys.argv[2])

class WasmHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".js": "application/javascript; charset=utf-8",
        ".pck": "application/octet-stream",
        ".html": "text/html; charset=utf-8",
        ".json": "application/json; charset=utf-8",
    }

    def end_headers(self):
        self.send_header("Cache-Control", "no-store, must-revalidate")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        super().end_headers()

    def log_message(self, format, *args):
        pass

handler = functools.partial(WasmHandler, directory=directory)
socketserver.TCPServer.allow_reuse_address = True
with socketserver.TCPServer(("127.0.0.1", port), handler) as httpd:
    httpd.serve_forever()
PY
HTTP_PID=$!
PIDS+=("${HTTP_PID}")

if [[ "${SPAWN_CLIENTS}" -gt 0 ]]; then
  echo "[DEMO1] Lanzando ${SPAWN_CLIENTS} cliente(s) nativo(s)..."
  for i in $(seq 1 "${SPAWN_CLIENTS}"); do
    godot --path "${PROJECT_DIR}" -- --host=127.0.0.1 --port="${WS_PORT}" --sim-latency-ms="${SIM_LATENCY_MS}" &
    PIDS+=("$!")
    sleep 0.3
  done
fi

cat <<BANNER_EOF

====================================================================
 ETAPA 1 - PLAYABLE VERTICAL SLICE: TROOPER CORE (ACTIVA)
--------------------------------------------------------------------
 Servidor WebSocket (30 Hz): ws://127.0.0.1:${WS_PORT}
 Cliente WebGL 2.0 (HTTP):   http://127.0.0.1:${HTTP_PORT}/?host=127.0.0.1&port=${WS_PORT}

 Instrucciones rapidas:
   1. Abre la URL en 1 o mas pestanas (Chrome / Firefox).
   2. En el menu de despliegue elige faccion (Guerra de las Maquinas /
      Guerra de Liberacion), una de las 4 clases y el punto de spawn.
   3. Controles:
      WASD moverse | Shift esprint | Ctrl/Alt rodada tactica
      Space salto (mantener en el aire = JETPACK en clases con propulsor)
      Click izq. disparar | R recargar | V camara 1ra/3ra persona
      M menu de despliegue | ESC liberar raton
      F1 latencia simulada 120 ms | F2 prueba anti-tamper
      F3 trazas de convergencia de reticula | F4 panel telemetria
   4. Prueba la plataforma elevada (solo accesible con jetpack) y la
      puerta baja al sur (solo atravesable rodando).
   5. Hot-edit: edita cualquier .tres en
      godot_project/shared/data/{weapons,classes,factions}/ y redeploy (M).

 Presiona Ctrl+C para detener servidor y clientes limpiamente.
====================================================================
BANNER_EOF

wait "${SERVER_PID}"
