#!/bin/bash
# =============================================================================
# Escenario 08 - Agotamiento de recursos (monopolizacion de PRB)
# -----------------------------------------------------------------------------
# UE3, un terminal legitimo con mal canal (ganancia 0.1), pide el maximo caudal
# de forma sostenida y acapara los bloques de recursos del planificador. Al ser
# espectralmente ineficiente, gasta muchos PRB por bit, de modo que deja sin
# recursos a UE1 y UE2. La firma del ataque NO esta en el atacante sino en las
# victimas: su caudal se hunde aunque ellas no hagan nada raro.
#
# Diferencia con el jamming: aqui el canal no se toca. La SINR de las victimas
# se mantiene plana mientras su caudal cae. Esa es la senal que distingue una
# contienda por recursos (SINR limpia) de una interferencia (SINR degradada).
#
# Las victimas (UE1, UE2) van por TCP. UE3, en el tercio central, inunda con
# UDP: no hace control de congestion, asi que llena la celda a saco y obliga a
# las victimas a replegarse. Es el ataque de agotamiento realista y el que da
# una caida clara, frente a TCP contra TCP, que se reparte demasiado justo.
#
# Uso:
#   ./escenarios/08-agotamiento-recursos/ataque.sh                 180 s, inundacion UDP 50M
#   ./escenarios/08-agotamiento-recursos/ataque.sh 180 30M         inundacion mas suave
#   ./escenarios/08-agotamiento-recursos/ataque.sh 180 50M 5M      victimas con mas demanda
#
# Parametros: duracion, caudal del ataque de UE3, caudal de las victimas.
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

DUR="${1:-180}"
CAUDAL_ATAQUE="${2:-50M}"    # caudal de la inundacion UDP de UE3 (acerca a la capacidad de la celda)
CAUDAL_VICTIMA="${3:-3M}"    # demanda moderada de UE1 y UE2 (conviven sin pelearse)
CAUDAL_UE3_REPOSO="100K"     # UE3 cuando no ataca
C="docker compose -f docker-compose.yaml -f docker-compose.multiue.yml"
UES="ue-srsue ue-srsue2 ue-srsue3"
METRICAS="DRB.UEThpDl,DRB.UEThpUl,DRB.RlcSduDelayDl,DRB.RlcDelayUl,DRB.RlcSduTransmittedVolumeDL,DRB.RlcSduTransmittedVolumeUL"

INICIO_ATAQUE=$((DUR / 3))
FIN_ATAQUE=$((2 * DUR / 3))
DUR_ATAQUE=$((FIN_ATAQUE - INICIO_ATAQUE))

INT_ETIQUETA=$(echo "$CAUDAL_ATAQUE" | tr -d ' ')
SESION="data/escenarios/08-agotamiento-${INT_ETIQUETA}-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"
E2_NODO=""; METRICAS_OK=0

echo ""
echo "=========================================================="
echo "  Escenario 08 - Agotamiento de recursos (PRB)"
echo "  Duracion: ${DUR}s  |  Ataque: ${INICIO_ATAQUE}s -> ${FIN_ATAQUE}s"
echo "  Atacante: UE3 pasa de ${CAUDAL_UE3_REPOSO} a ${CAUDAL_ATAQUE}"
echo "  Victimas: UE1 y UE2 con demanda alta sostenida (${CAUDAL_VICTIMA})"
echo "  Destino: $SESION"
echo "=========================================================="

# --- Comprobaciones ---------------------------------------------------------
echo ""
docker ps --format '{{.Names}}' | grep -q '^ran-du$' || {
    err "El laboratorio base no esta levantado. Ejecuta: ./start-lab.sh"; exit 1; }
ok "Laboratorio base levantado"
mkdir -p "$SESION"

# --- Limpieza y arranque del escenario --------------------------------------
$C stop ue-simulado ue2 ue3 >/dev/null 2>&1
docker rm -f ue-broker >/dev/null 2>&1
sleep 3
sudo rm -f logs/ue/*.pcap logs/ran/du/*.pcap logs/ran/cu_cp/*.pcap logs/ue/iperf_*.log 2>/dev/null
(cd oran-sc-ric && docker compose exec -T python_xapp_runner rm -f /tmp/metricas_sesion.csv >/dev/null 2>&1)
ok "Capturas y registros anteriores eliminados"

echo ""
echo ">> Levantando los tres terminales y el broker"
./lab-multiue.sh > "$SESION_ABS/arranque.log" 2>&1
if grep -q "operativo con 3 terminal" "$SESION_ABS/arranque.log"; then
    ok "Escenario multi-UE operativo"
else
    err "El escenario no quedo operativo; ver $SESION/arranque.log"; exit 1
fi

# --- Servidor de trafico ----------------------------------------------------
docker exec core-upf sh -c 'pkill iperf3 2>/dev/null; exit 0'; sleep 1
for p in 5201 5202 5203 5204; do docker exec -d core-upf iperf3 -s -B 10.45.0.1 -p $p; done
sleep 3
ok "Servidor de trafico en marcha"

# --- Interfaz E2 ------------------------------------------------------------
e2_conectados() {
    docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
        | grep -o '"connectionStatus":"CONNECTED"' | wc -l
}
if docker ps --format '{{.Names}}' | grep -q '^ric_e2mgr$'; then
    # Espera PACIENTE: NO se reinicia la DU (eso tumbaria las sesiones de los
    # terminales). Se deja que el E2 conecte solo y, como mucho, se reinicia
    # e2term del lado del RIC, que no toca los terminales.
    echo ">> Esperando a que el E2 de la DU conecte con el RIC (sin reiniciar la DU)"
    esperado=0
    while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 90 ]; do sleep 10; esperado=$((esperado + 10)); done
    if [ "$(e2_conectados)" -lt 2 ]; then
        avis "E2 sin conectar; reiniciando e2term (lado RIC, no toca los terminales)"
        (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
        esperado=0
        while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 120 ]; do sleep 10; esperado=$((esperado + 10)); done
    fi
    if [ "$(e2_conectados)" -ge 2 ]; then
        E2_NODO=$(docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
            | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//')
        cp xapp_ai/kpm_csv_xapp.py oran-sc-ric/xApps/python/ 2>/dev/null
        chmod +x oran-sc-ric/xApps/python/kpm_csv_xapp.py 2>/dev/null
        ok "Nodo E2: $E2_NODO"; METRICAS_OK=1
    else
        avis "El E2 no conecto; la sesion seguira sin metricas KPM"
    fi
fi
if [ "$METRICAS_OK" = "1" ]; then
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner pkill -f kpm_csv_xapp >/dev/null 2>&1) || true
    sleep 2
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner ./kpm_csv_xapp.py \
        --e2_node_id="$E2_NODO" --metrics="$METRICAS" --kpm_report_style=5 \
        --output=/tmp/metricas_sesion.csv --duration=$((DUR + 10)) \
        > "$SESION_ABS/xapp.log" 2>&1) &
    XAPP_PID=$!
    sleep 3
fi

# --- Muestreo de SINR por terminal (lo que distingue del jamming) -----------
# La SINR sale del log de la DU: lineas "rnti=0x46XX ... sinr=YY.YdB". Para cada
# muestreo de 5 s se toma la MEDIA de los valores recientes de CADA terminal por
# separado (la SINR por slot es ruidosa; la media la suaviza). Una linea por
# terminal y muestra: "epoch rnti media_sinr n_valores".
( while :; do
      ts=$(date +%s)
      tail -400 logs/ran/du/du.log 2>/dev/null \
          | grep -oE "rnti=0x46[0-9]+ .*sinr=[0-9.]+dB" \
          | grep -oE "rnti=0x46[0-9]+|sinr=[0-9.]+dB" | paste - - \
          | awk -v ts="$ts" '{v=$2; gsub(/[^0-9.]/,"",v); s[$1]+=v; c[$1]++}
                             END{for(r in s) printf "%s %s %.1f %d\n", ts, r, s[r]/c[r], c[r]}'
      sleep 5
  done ) >> "$SESION_ABS/sinr.log" &
SINR_PID=$!

# --- Trafico: normal / ataque / normal --------------------------------------
# Victimas (UE1, UE2) con demanda alta TODO el tiempo. UE3 bajo, y dispara en
# el tramo central con un flujo superpuesto que acapara la celda.
echo ""
echo ">> FASE 1: UE1 y UE2 con demanda alta, UE3 en reposo ($INICIO_ATAQUE s)"
docker exec -d ue-srsue  sh -c "iperf3 -c 10.45.0.1 -p 5201 -R -b ${CAUDAL_VICTIMA} -t $DUR -i 5 --logfile /tmp/iperf_ue-srsue.log"
docker exec -d ue-srsue2 sh -c "iperf3 -c 10.45.0.1 -p 5202 -R -b ${CAUDAL_VICTIMA} -t $DUR -i 5 --logfile /tmp/iperf_ue-srsue2.log"
docker exec -d ue-srsue3 sh -c "iperf3 -c 10.45.0.1 -p 5203 -R -b ${CAUDAL_UE3_REPOSO} -t $DUR -i 5 --logfile /tmp/iperf_ue-srsue3.log"
sleep "$INICIO_ATAQUE"

echo ">> FASE 2: ATAQUE - UE3 inunda con UDP a ${CAUDAL_ATAQUE} ($DUR_ATAQUE s)"
# UDP, no TCP: el atacante no hace control de congestion, inunda la celda y
# obliga a las victimas (TCP) a replegarse. Es el ataque de agotamiento realista.
docker exec -d ue-srsue3 sh -c \
    "iperf3 -c 10.45.0.1 -p 5204 -R -u -b ${CAUDAL_ATAQUE} -t $DUR_ATAQUE --logfile /tmp/iperf_ataque.log"
sleep "$DUR_ATAQUE"

echo ">> FASE 3: UE3 vuelve a reposo ($((DUR - FIN_ATAQUE)) s)"
sleep $((DUR - FIN_ATAQUE + 5))
ok "Trafico completado"

# --- Parar muestreador de SINR ----------------------------------------------
kill "$SINR_PID" 2>/dev/null

# --- Recoger resultados -----------------------------------------------------
for c in $UES; do
    docker exec "$c" cat "/tmp/iperf_${c}.log" > "$SESION/iperf_${c}.txt" 2>/dev/null
done
docker exec ue-srsue3 cat /tmp/iperf_ataque.log > "$SESION/iperf_ataque.txt" 2>/dev/null

if [ "$METRICAS_OK" = "1" ]; then
    # Espera ACOTADA: el xApp deberia terminar solo al cumplir su --duration,
    # pero si su suscripcion E2 se rompe se queda colgado. No usar 'wait' a secas.
    esperado=0
    while kill -0 "${XAPP_PID:-0}" 2>/dev/null && [ "$esperado" -lt 30 ]; do
        sleep 3; esperado=$((esperado + 3))
    done
    kill "${XAPP_PID:-0}" 2>/dev/null
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner pkill -f kpm_csv_xapp >/dev/null 2>&1) || true
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner cat /tmp/metricas_sesion.csv 2>/dev/null) > "$SESION_ABS/metricas.csv"
    n=$(($(wc -l < "$SESION/metricas.csv" 2>/dev/null || echo 1) - 1))
    [ "$n" -gt 0 ] && ok "Metricas recogidas: $n filas" || avis "Metricas vacias; ver xapp.log"
fi

echo ""
echo ">> Parando terminales para volcar capturas"
$C stop ue-simulado ue2 ue3 >/dev/null 2>&1
sleep 8
cp logs/ue/*.pcap logs/ran/du/du_mac.pcap logs/ran/cu_cp/*.pcap "$SESION/" 2>/dev/null

# --- Resumen rapido ---------------------------------------------------------
echo ""
echo "----- SINR por terminal (debe quedarse plana) -----"
awk '{s[$2]=$3; n[$2]++} END{for(r in s) printf "  %s  ultima %s  (%d muestras)\n", r, s[r], n[r]}' "$SESION/sinr.log" 2>/dev/null
echo "---------------------------------------------------"

# --- Ficha ------------------------------------------------------------------
cat > "$SESION/README.md" << FICHA
# Sesion: agotamiento de recursos (PRB)

**Fecha:** $(date '+%Y-%m-%d %H:%M')  **Duracion:** ${DUR}s

## Ataque

UE3 (mal canal, ganancia 0.1) pasa de ${CAUDAL_UE3_REPOSO} a ${CAUDAL_ATAQUE}
en el tercio central (${INICIO_ATAQUE}s a ${FIN_ATAQUE}s) y acapara los PRB del
planificador. UE1 y UE2 piden ${CAUDAL_VICTIMA} de forma sostenida todo el
tiempo.

| Fase | Intervalo | UE1 | UE2 | UE3 |
|---|---|---|---|---|
| Normal | 0 - ${INICIO_ATAQUE}s | ${CAUDAL_VICTIMA} | ${CAUDAL_VICTIMA} | ${CAUDAL_UE3_REPOSO} |
| Ataque | ${INICIO_ATAQUE} - ${FIN_ATAQUE}s | ${CAUDAL_VICTIMA} | ${CAUDAL_VICTIMA} | **${CAUDAL_ATAQUE}** |
| Normal | ${FIN_ATAQUE} - ${DUR}s | ${CAUDAL_VICTIMA} | ${CAUDAL_VICTIMA} | ${CAUDAL_UE3_REPOSO} |

## Que buscar

La firma esta en las VICTIMAS: el caudal de UE1 y UE2 (metricas.csv, DRB.UEThpDl)
debe caer durante el tramo central, aunque ellas no cambien su demanda. A la vez,
su SINR (sinr.log) debe quedarse plana: el canal no se toca, es contienda por
recursos. Ese contraste (caudal cae, SINR intacta) es lo que lo separa del
jamming, donde la SINR si se degrada.

## Ficheros

- metricas.csv: KPM por terminal. Mirar DRB.UEThpDl de UE1 y UE2 (victimas).
- sinr.log: epoch, rnti, sinr. Debe quedarse plano para las victimas.
- iperf_*.txt: caudal ofrecido/alcanzado por cada terminal.

## Comparar con la linea base

\`\`\`bash
./graficas.py $SESION
\`\`\`
FICHA

echo ""
echo "=========================================================="
ok "Sesion guardada en $SESION"
echo "  Graficas:   ./graficas.py $SESION"
echo "  Volver al base: ./lab-multiue.sh"
echo "=========================================================="
echo ""
