#!/usr/bin/env bash
# Escenario 09 - ataque con captura de red.
#
# Lanza el ataque normal (ataque.sh, con sus 3 fases) y, en paralelo, captura el
# trafico E2AP/SCTP dentro de la netns de ric_e2term con un sidecar tcpdump
# (imagen local/apache-lab, que ya trae tcpdump). La captura arranca cuando
# ataque.sh entra en FASE 1, de modo que e2term ya esta estable (si ataque.sh
# tuvo que reiniciarlo durante la espera del E2, el reinicio ya ha ocurrido).
#
# Resultado: un .pcap con linea base + ataque + post-ataque, alineado en el
# tiempo con ric_metricas.csv. Abrelo en Wireshark con el filtro  e2ap.
#
# Uso:
#   ./escenarios/09-xapp-maliciosa/atacar_con_captura.sh
set -uo pipefail

RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$RAIZ"

ATAQUE="escenarios/09-xapp-maliciosa/ataque.sh"
OUT="data/escenarios/09-xapp-maliciosa/captura"
mkdir -p "$OUT"
PCAP="e2_$(date +%Y%m%d-%H%M).pcap"
LOG="$(mktemp)"

echo "=========================================================="
echo "  Escenario 09 - ataque + captura E2AP/SCTP"
echo "  pcap: $OUT/$PCAP"
echo "=========================================================="

# Comprobar imagen con tcpdump
if ! docker images --format '{{.Repository}}' | grep -q '^local/apache-lab$'; then
  echo "[ERROR] No existe la imagen local/apache-lab (la del escenario 07, con tcpdump)."
  echo "        Reconstruyela o dime y usamos otra. Abortando."
  exit 1
fi

# Limpiar un sidecar previo si quedo colgado
docker rm -f e2cap >/dev/null 2>&1 || true

# Parar la captura pase lo que pase al salir
limpiar() {
  docker stop e2cap >/dev/null 2>&1 || true
  rm -f "$LOG" 2>/dev/null || true
}
trap limpiar EXIT INT TERM

# 1) Lanzar el ataque en segundo plano, volcando su salida a un log
echo "[..] Lanzando ataque.sh en segundo plano"
bash "$ATAQUE" >"$LOG" 2>&1 &
ATAQUE_PID=$!

# 2) Esperar a que entre en FASE 1 (e2term ya estable)
echo "[..] Esperando a que ataque.sh llegue a FASE 1"
until grep -q "FASE 1" "$LOG" 2>/dev/null; do
  sleep 1
  if ! kill -0 "$ATAQUE_PID" 2>/dev/null; then
    echo "[ERROR] ataque.sh termino antes de la FASE 1. Salida:"
    cat "$LOG"
    exit 1
  fi
done

# 3) Comprobar que e2term esta vivo y arrancar la captura
if ! docker ps --format '{{.Names}}' | grep -q '^ric_e2term$'; then
  echo "[ERROR] ric_e2term no esta levantado; no puedo capturar."
  exit 1
fi
echo "[OK] FASE 1 en curso. Iniciando captura en la netns de ric_e2term"
docker run -d --rm --name e2cap \
  --network container:ric_e2term \
  -v "$RAIZ/$OUT:/out" \
  local/apache-lab \
  tcpdump -i any -w "/out/$PCAP" -U sctp >/dev/null 2>&1

sleep 2
if ! docker ps --format '{{.Names}}' | grep -q '^e2cap$'; then
  echo "[ERROR] La captura no arranco. Puede que la imagen no tenga permisos de red."
  exit 1
fi
echo "[OK] Capturando trafico SCTP (E2AP)"

# 4) Esperar a que ataque.sh termine sus 3 fases
echo "[..] Dejando correr el ataque (seguimiento de ataque.sh):"
tail -n +1 -f "$LOG" &
TAIL_PID=$!
while kill -0 "$ATAQUE_PID" 2>/dev/null; do sleep 1; done
kill "$TAIL_PID" 2>/dev/null || true

# 5) Un poco mas de captura y parar
echo "[..] Post-ataque: 10 s mas de captura"
sleep 10
docker stop e2cap >/dev/null 2>&1 || true

# Tamano del pcap
BYTES=$(stat -c%s "$OUT/$PCAP" 2>/dev/null || echo 0)
echo "=========================================================="
echo "[OK] Captura terminada: $OUT/$PCAP  (${BYTES} bytes)"
echo "     Verla en Wireshark:  wireshark $OUT/$PCAP   y filtro:  e2ap"
echo "     Para la grafica, pasame el .pcap."
echo "=========================================================="
