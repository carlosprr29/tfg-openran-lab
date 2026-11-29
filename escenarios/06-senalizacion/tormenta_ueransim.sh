#!/bin/bash
# =============================================================================
# Tormenta de registros con UERANSIM.
# Lanza oleadas de N terminales contra el AMF y mide el ritmo de registros en el
# log del AMF. Cada oleada reinicia el contenedor de UERANSIM con 'nr-ue -n N',
# que registra N terminales (IMSI 100..99+N) de golpe.
#
# Requiere el gNB de UERANSIM levantado (ueransim-gnb) y los IMSIs atacantes
# dados de alta (provision_atacantes.sh).
#
# Uso:
#   ./escenarios/06-senalizacion/tormenta_ueransim.sh                 60s, 100 UE/oleada, cada 12s
#   ./escenarios/06-senalizacion/tormenta_ueransim.sh 60 50 10        60s, 50 UE/oleada, cada 10s
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

DUR_TORMENTA="${1:-60}"   # segundos de tormenta
NUE="${2:-100}"           # terminales por oleada
INTERVALO="${3:-12}"      # segundos entre oleadas
AMFLOG="logs/open5gs/amf.log"
UE_YAML="$PWD/escenarios/06-senalizacion/ueransim-ue.yaml"

reg_count() { grep -ac "Registration request" "$AMFLOG" 2>/dev/null || echo 0; }

docker ps --format '{{.Names}}' | grep -q '^ueransim-gnb$' || {
    echo "ERROR: levanta antes el gNB (ueransim-gnb)"; exit 1; }
[ -f "$AMFLOG" ] || { echo "ERROR: no encuentro $AMFLOG"; exit 1; }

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
echo "  Tormenta de registros (UERANSIM)"
echo "  Oleadas de $NUE terminales cada ${INTERVALO}s, durante ${DUR_TORMENTA}s"
echo "############################################################"
echo ""

# Muestreo de la CPU del AMF en segundo plano (cada 2 s)
CPUFILE="$(mktemp)"
( while :; do
      docker stats --no-stream --format "{{.CPUPerc}}" core-amf 2>/dev/null | tr -d '%'
      sleep 2
  done >> "$CPUFILE" ) &
CPUPID=$!

n0=$(reg_count); t0=$(date +%s)
fin=$(( t0 + DUR_TORMENTA ))
oleada=0
while [ "$(date +%s)" -lt "$fin" ]; do
    oleada=$((oleada + 1))
    lanzar_oleada
    echo "  oleada $oleada: $NUE terminales lanzados"
    sleep "$INTERVALO"
done
docker rm -f ueransim-ue >/dev/null 2>&1
n1=$(reg_count); t1=$(date +%s)

kill "$CPUPID" >/dev/null 2>&1
pico=$(sort -nr "$CPUFILE" 2>/dev/null | head -1)
rm -f "$CPUFILE"

total=$((n1 - n0)); dur=$((t1 - t0))
echo ""
echo "----- Resultado -----"
echo "  Oleadas lanzadas:    $oleada"
echo "  Registros en el AMF: $total  en ${dur}s"
if [ "$dur" -gt 0 ]; then
    awk "BEGIN{printf \"  Ritmo: %.1f registros/s  (%.0f/min)\n\", $total/$dur, 60*$total/$dur}"
fi
echo "  CPU pico del AMF:    ${pico:-?}%"
echo "---------------------"
# Linea resumen para la curva: ritmo/min  cpu_pico
if [ "$dur" -gt 0 ]; then
    awk "BEGIN{printf \"RESUMEN  %.0f  %s\n\", 60*$total/$dur, \"${pico:-0}\"}"
fi
