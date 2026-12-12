#!/bin/bash
# =============================================================================
# Escenario 09 - xApp maliciosa (abuso de la plataforma RIC)
# -----------------------------------------------------------------------------
# Una xApp legitima (kpm_csv_xapp) corre durante toda la sesion y representa la
# actividad normal del RIC: una suscripcion a 1 s. En el tercio central entra la
# xApp maliciosa, que crea una avalancha de suscripciones E2 de periodo abusivo
# y satura la mensajeria y los recursos del controlador.
#
# El dano NO esta en la radio (el caudal de los terminales no cambia) sino en la
# salud del propio RIC. Por eso se mide la CPU y la memoria de los contenedores
# del RIC como serie temporal en tres fases: normal, ataque, normal. El pico
# durante el ataque es la anomalia que debe aprender el monitor de IA.
#
# Uso:
#   ./escenarios/09-xapp-maliciosa/ataque.sh                 180 s, 20 subs, periodo 10 ms
#   ./escenarios/09-xapp-maliciosa/ataque.sh 180 40 10       mas suscripciones
#   ./escenarios/09-xapp-maliciosa/ataque.sh 180 20 50       periodo menos agresivo
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

DUR="${1:-180}"
NUM_SUBS="${2:-20}"
PERIOD_MS="${3:-10}"
DIR="escenarios/09-xapp-maliciosa"
METRICAS="DRB.UEThpDl,DRB.UEThpUl,DRB.RlcSduDelayDl"

INICIO_ATAQUE=$((DUR / 3))
FIN_ATAQUE=$((2 * DUR / 3))
DUR_ATAQUE=$((FIN_ATAQUE - INICIO_ATAQUE))

SESION="data/escenarios/09-xapp-maliciosa-${NUM_SUBS}subs-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"
E2_NODO=""

echo ""
echo "=========================================================="
echo "  Escenario 09 - xApp maliciosa (abuso de la plataforma RIC)"
echo "  Duracion: ${DUR}s  |  Ataque: ${INICIO_ATAQUE}s -> ${FIN_ATAQUE}s"
echo "  Avalancha: ${NUM_SUBS} suscripciones, periodo ${PERIOD_MS} ms"
echo "  Destino: $SESION"
echo "=========================================================="
echo ""

# --- Comprobaciones ---------------------------------------------------------
docker ps --format '{{.Names}}' | grep -q '^ran-du$' || { err "Laboratorio base sin levantar. Ejecuta: ./start-lab.sh"; exit 1; }
docker ps --format '{{.Names}}' | grep -q '^ric_e2mgr$' || { err "El RIC no esta levantado."; exit 1; }
ok "Laboratorio base y RIC levantados"
mkdir -p "$SESION"

# --- Contenedores del RIC a vigilar -----------------------------------------
RIC_CTRS=$(docker ps --format '{{.Names}}' | grep -E '^ric' | tr '\n' ' ')
docker ps --format '{{.Names}}' | grep -q '^python_xapp_runner$' && RIC_CTRS="$RIC_CTRS python_xapp_runner"
echo "   Vigilando: $RIC_CTRS"

# --- Interfaz E2 (espera paciente, sin reiniciar la DU) ---------------------
e2_conectados() { docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null | grep -o '"connectionStatus":"CONNECTED"' | wc -l; }
echo ">> Esperando a que el E2 de la DU conecte con el RIC"
esperado=0
while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 90 ]; do sleep 10; esperado=$((esperado + 10)); done
if [ "$(e2_conectados)" -lt 2 ]; then
    avis "E2 sin conectar; reiniciando e2term (lado RIC, no toca los terminales)"
    (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
    esperado=0
    while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 120 ]; do sleep 10; esperado=$((esperado + 10)); done
fi
[ "$(e2_conectados)" -ge 2 ] || { err "El E2 no conecto; sin el no hay suscripciones que abusar."; exit 1; }
E2_NODO=$(docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//')
ok "Nodo E2: $E2_NODO"

# --- Desplegar las xApps (legitima y maliciosa) -----------------------------
cp xapp_ai/kpm_csv_xapp.py oran-sc-ric/xApps/python/ 2>/dev/null
cp "$DIR/xapp_malicioso.py" oran-sc-ric/xApps/python/ 2>/dev/null
chmod +x oran-sc-ric/xApps/python/kpm_csv_xapp.py oran-sc-ric/xApps/python/xapp_malicioso.py 2>/dev/null
(cd oran-sc-ric && docker compose exec -T python_xapp_runner pkill -f "kpm_csv_xapp|xapp_malicioso" >/dev/null 2>&1) || true
sleep 2

# --- Muestreador de salud del RIC (la serie para el monitor de IA) ----------
echo "epoch,contenedor,cpu_pct,mem" > "$SESION_ABS/ric_metricas.csv"
( while :; do
      ts=$(date +%s)
      docker stats --no-stream --format "{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}" $RIC_CTRS 2>/dev/null \
          | while IFS='|' read -r name cpu mem; do
                echo "$ts,$name,${cpu%\%},${mem%% *}"
            done
      sleep 2
  done ) >> "$SESION_ABS/ric_metricas.csv" &
SAMPLER_PID=$!
ok "Muestreando CPU y memoria del RIC cada 2 s"

# --- xApp legitima: actividad normal durante toda la sesion -----------------
(cd oran-sc-ric && docker compose exec -T python_xapp_runner python3 ./kpm_csv_xapp.py \
    --e2_node_id="$E2_NODO" --metrics="$METRICAS" --kpm_report_style=5 \
    --output=/tmp/benigno.csv --duration=$((DUR + 10)) \
    > "$SESION_ABS/benigno.log" 2>&1) &
BENIGNO_PID=$!
sleep 5
ok "xApp legitima en marcha (actividad normal del RIC)"

# --- Fases ------------------------------------------------------------------
echo ""
echo ">> FASE 1: solo la xApp legitima ($INICIO_ATAQUE s)"
sleep "$INICIO_ATAQUE"

echo ">> FASE 2: ATAQUE - entra la xApp maliciosa ($DUR_ATAQUE s)"
INICIO_ABS=$(date +%s)
(cd oran-sc-ric && docker compose exec -T python_xapp_runner python3 ./xapp_malicioso.py \
    --e2_node_id="$E2_NODO" --http_server_port=8093 --rmr_port=4563 \
    --metrics="$METRICAS" --num_subs="$NUM_SUBS" --period_ms="$PERIOD_MS" \
    --duration="$DUR_ATAQUE" > "$SESION_ABS/malicioso.log" 2>&1) &
sleep "$DUR_ATAQUE"
FIN_ABS=$(date +%s)

echo ">> FASE 3: la xApp maliciosa para, sigue solo la legitima ($((DUR - FIN_ATAQUE)) s)"
(cd oran-sc-ric && docker compose exec -T python_xapp_runner pkill -f xapp_malicioso >/dev/null 2>&1) || true
sleep $((DUR - FIN_ATAQUE + 5))
ok "Sesion completada"

# --- Parar muestreador y xApps ----------------------------------------------
kill "$SAMPLER_PID" 2>/dev/null
(cd oran-sc-ric && docker compose exec -T python_xapp_runner pkill -f "kpm_csv_xapp|xapp_malicioso" >/dev/null 2>&1) || true

# --- Resumen: CPU del RIC por fase ------------------------------------------
echo ""
echo "----- CPU media del RIC por fase (normal vs ataque) -----"
awk -F, -v i="$INICIO_ABS" -v f="$FIN_ABS" '
    NR>1 && $1 ~ /^[0-9]+$/ {
        fase = ($1<i ? "1-normal" : ($1<f ? "2-ATAQUE" : "3-normal"));
        cpu=$3+0; s[$2"|"fase]+=cpu; n[$2"|"fase]++;
    }
    END { for (k in s) printf "  %-24s media=%.1f%%  (n=%d)\n", k, s[k]/n[k], n[k] }
' "$SESION/ric_metricas.csv" 2>/dev/null | sort
echo "---------------------------------------------------------"

# --- Ficha ------------------------------------------------------------------
cat > "$SESION/README.md" << FICHA
# Sesion: xApp maliciosa (abuso de la plataforma RIC)

**Fecha:** $(date '+%Y-%m-%d %H:%M')  **Duracion:** ${DUR}s
**Ataque:** $INICIO_ABS -> $FIN_ABS (epoch)  |  ${NUM_SUBS} subs, periodo ${PERIOD_MS} ms

## Ataque

Una xApp legitima (1 suscripcion a 1 s) corre toda la sesion. En el tercio
central entra la xApp maliciosa, que crea ${NUM_SUBS} suscripciones E2 con
periodo de informe de ${PERIOD_MS} ms (abusivo), saturando la mensajeria del RIC.

## Que buscar

En ric_metricas.csv, la CPU y la memoria de los contenedores del RIC
(ric_e2term, ric_submgr, ric_e2mgr, ...) deben dispararse durante el tramo
central y volver a la normalidad al parar la xApp maliciosa. Esa es la anomalia
que vigilaria el monitor de IA. Es una serie temporal lista para el detector.

## Ficheros

- ric_metricas.csv: epoch, contenedor, cpu_pct, mem. La serie de salud del RIC.
- malicioso.log: salida de la xApp maliciosa (suscripciones aceptadas).
- benigno.log: salida de la xApp legitima.
FICHA

echo ""
echo "=========================================================="
ok "Sesion guardada en $SESION"
echo "=========================================================="
echo ""
