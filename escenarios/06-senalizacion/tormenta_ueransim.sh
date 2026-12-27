#!/bin/bash
# =============================================================================
# Tormenta de registros con UERANSIM (escenario 06) - con captura temporal.
# -----------------------------------------------------------------------------
# Estructura la sesion en tres tramos: normal / tormenta / normal. En el tramo
# central lanza oleadas de N terminales UERANSIM contra el AMF; cada oleada
# reinicia el contenedor con 'nr-ue -n N', que registra N terminales de golpe.
#
# La novedad frente a la version anterior: un registrador en segundo plano que
# cada 5 s guarda en registros_serie.log el numero de registros acumulados en el
# AMF y su CPU. Con esa serie el detector ve el RITMO de registros a lo largo del
# tiempo (tranquilo en los tramos normales, disparado en la tormenta), que es la
# senal que de verdad delata el ataque.
#
# Requiere el gNB de UERANSIM levantado (ueransim-gnb). Los IMSIs atacantes se
# dan de alta y se borran solos (provision_atacantes.sh / limpiar_atacantes.sh).
#
# Uso:
#   ./escenarios/06-senalizacion/tormenta_ueransim.sh               tormenta 60s, 100 UE/oleada, cada 12s, 60s normal a cada lado
#   ./escenarios/06-senalizacion/tormenta_ueransim.sh 60 50 10 60   tormenta 60s, 50 UE/oleada, cada 10s, 60s normal
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

DUR_TORMENTA="${1:-60}"   # segundos de tormenta (tramo central)
NUE="${2:-100}"           # terminales por oleada
INTERVALO="${3:-12}"      # segundos entre oleadas
NORMAL="${4:-60}"         # segundos de tramo normal antes y despues
AMFLOG="logs/open5gs/amf.log"
UE_YAML="$PWD/escenarios/06-senalizacion/ueransim-ue.yaml"

SESION="data/escenarios/06-senalizacion-ueransim-${NUE}ue-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"

reg_count() { grep -ac "Registration request" "$AMFLOG" 2>/dev/null || echo 0; }

# --- Comprobaciones ---------------------------------------------------------
docker ps --format '{{.Names}}' | grep -q '^ueransim-gnb$' || {
    echo "ERROR: levanta antes el gNB de UERANSIM (ueransim-gnb)"; exit 1; }
[ -f "$AMFLOG" ] || { echo "ERROR: no encuentro $AMFLOG"; exit 1; }

mkdir -p "$SESION"

lanzar_oleada() {
    docker rm -f ueransim-ue >/dev/null 2>&1
    docker run -d --name ueransim-ue \
        --network tfg-openran-lab_oran_5g_net \
        --cap-add NET_ADMIN --device /dev/net/tun \
        -v "${UE_YAML}:/ueransim/config/ue.yaml:ro" \
        local/ueransim:latest ./build/nr-ue -c config/ue.yaml -n "$NUE" >/dev/null 2>&1
}

echo ""
echo "############################################################"
echo "  Tormenta de registros (UERANSIM) - con captura temporal"
echo "  Normal ${NORMAL}s | Tormenta ${DUR_TORMENTA}s (${NUE} UE/oleada cada ${INTERVALO}s) | Normal ${NORMAL}s"
echo "  Destino: $SESION"
echo "############################################################"
echo ""

# Dar de alta los IMSIs atacantes
./escenarios/06-senalizacion/provision_atacantes.sh "$NUE"

# --- Registrador de la serie temporal (en segundo plano) --------------------
# Cada 5 s: tiempo relativo, registros acumulados en el AMF y CPU del AMF.
# La primera linea marca la ventana de ataque en segundos relativos.
INICIO_LOG=$(date +%s)
echo "# ataque ${NORMAL} $((NORMAL + DUR_TORMENTA))" > "$SESION_ABS/registros_serie.log"
( while :; do
      t_rel=$(( $(date +%s) - INICIO_LOG ))
      reg=$(reg_count)
      cpu=$(docker stats --no-stream --format "{{.CPUPerc}}" core-amf 2>/dev/null | tr -d '%')
      echo "$t_rel $reg ${cpu:-0}"
      sleep 5
  done >> "$SESION_ABS/registros_serie.log" ) &
LOGPID=$!

# --- FASE 1: normal (sin tormenta) ------------------------------------------
echo ">> FASE 1: normal, sin tormenta (${NORMAL}s)"
sleep "$NORMAL"

# --- FASE 2: tormenta -------------------------------------------------------
echo ">> FASE 2: TORMENTA (${DUR_TORMENTA}s)"
fin=$(( $(date +%s) + DUR_TORMENTA ))
oleada=0
while [ "$(date +%s)" -lt "$fin" ]; do
    oleada=$((oleada + 1))
    lanzar_oleada
    echo "  oleada $oleada: $NUE terminales lanzados"
    sleep "$INTERVALO"
done
docker rm -f ueransim-ue >/dev/null 2>&1

# --- FASE 3: normal (sin tormenta) ------------------------------------------
echo ">> FASE 3: normal, vuelta a la calma (${NORMAL}s)"
sleep "$NORMAL"

# --- Parar el registrador ---------------------------------------------------
kill "$LOGPID" 2>/dev/null

# --- Borrar los IMSIs atacantes ---------------------------------------------
./escenarios/06-senalizacion/limpiar_atacantes.sh

# --- Resumen ----------------------------------------------------------------
echo ""
echo "----- Serie de registros guardada en registros_serie.log -----"
awk 'NR>1{print}' "$SESION_ABS/registros_serie.log" | tail -1 \
    | awk '{printf "  Ultimo: t=%ss  registros_acumulados=%s  CPU_AMF=%s%%\n", $1, $2, $3}'
pico=$(awk 'NR>1{print $3}' "$SESION_ABS/registros_serie.log" | sort -nr | head -1)
echo "  CPU pico del AMF: ${pico:-?}%"

cat > "$SESION/README.md" << FICHA
# Sesion: tormenta de senalizacion (UERANSIM)

**Fecha:** $(date '+%Y-%m-%d %H:%M')

## Ataque

Oleadas de ${NUE} terminales UERANSIM cada ${INTERVALO}s durante ${DUR_TORMENTA}s
(tramo central), con ${NORMAL}s de tramo normal antes y despues.

## Ficheros

- registros_serie.log: una linea cada 5 s con "t_rel registros_acumulados cpu_amf".
  La primera linea (#) marca la ventana de ataque en segundos relativos. El ritmo
  de registros por intervalo (diferencia de la columna acumulada) sube de forma
  clara durante la tormenta; esa es la senal del detector.
FICHA

echo ""
echo "=========================================================="
echo "[OK] Sesion guardada en $SESION"
echo "=========================================================="
echo ""
