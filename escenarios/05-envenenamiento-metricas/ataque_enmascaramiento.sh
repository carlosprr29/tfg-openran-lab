#!/bin/bash
# =============================================================================
# Escenario 05 (variante) - Enmascaramiento de un ataque real
# -----------------------------------------------------------------------------
# Aqui si hay un ataque de verdad: UE3 mete una rafaga de subida intensa en el
# tercio central (un terminal comprometido, como el escenario 01). La xApp de
# recoleccion, comprometida, lo esconde: en modo "hold" reporta para UE3 los
# ultimos valores normales previos a la rafaga, congelados, en vez de los reales
# disparados. Congela a la vez el caudal y el volumen, asi que lo reportado
# sigue siendo coherente y de magnitud normal: ni un umbral ni la comprobacion
# de coherencia saltan. El detector no ve el ataque. Solo el trafico real de
# iperf, y la columna _real del CSV, lo delatan.
#
# El caudal de la rafaga (segundo parametro) es la intensidad del ataque real.
#
# Uso:
#   ./escenarios/05-envenenamiento-metricas/ataque_enmascaramiento.sh            180 s, rafaga 5M
#   ./escenarios/05-envenenamiento-metricas/ataque_enmascaramiento.sh 180 10M    rafaga 10M
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."   # raiz del proyecto

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

DUR="${1:-180}"
CAUDAL_ATAQUE="${2:-5M}"        # intensidad de la rafaga real de UE3
C="docker compose -f docker-compose.yaml -f docker-compose.multiue.yml"
UES="ue-srsue ue-srsue2 ue-srsue3"
METRICAS="DRB.UEThpDl,DRB.UEThpUl,DRB.RlcSduDelayDl,DRB.RlcDelayUl,DRB.RlcSduTransmittedVolumeDL,DRB.RlcSduTransmittedVolumeUL"

# Caudal normal de subida de cada terminal
CAUDAL_NORMAL=("100K" "100K" "50K")
IDX_ATACANTE=2   # UE3

INICIO_ATAQUE=$((DUR / 3))
FIN_ATAQUE=$((2 * DUR / 3))
DUR_ATAQUE=$((FIN_ATAQUE - INICIO_ATAQUE))

INT_ETIQUETA=$(echo "$CAUDAL_ATAQUE" | tr -d ' ')
SESION="data/escenarios/05-enmascaramiento-${INT_ETIQUETA}-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"
E2_NODO=""

echo ""
echo "=========================================================="
echo "  Escenario 05 - Enmascaramiento de un ataque real"
echo "  Duracion: ${DUR}s  |  Ataque real: ${INICIO_ATAQUE}s -> ${FIN_ATAQUE}s"
echo "  Rafaga real de UE3: ${CAUDAL_ATAQUE}   (la xApp la esconde)"
echo "  Destino: $SESION"
echo "=========================================================="

# --- Comprobaciones ---------------------------------------------------------
echo ""
docker ps --format '{{.Names}}' | grep -q '^ran-du$' || {
    err "El laboratorio base no esta levantado. Ejecuta: ./start-lab.sh"; exit 1; }
docker ps --format '{{.Names}}' | grep -q '^ue-broker$' || {
    err "El broker no esta levantado. Ejecuta: ./lab-multiue.sh"; exit 1; }
ok "Laboratorio base y broker levantados"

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
METRICAS_OK=0
if docker ps --format '{{.Names}}' | grep -q '^ric_e2mgr$'; then
    echo ">> Esperando a que el E2 de la DU conecte con el RIC (sin tocar la DU)"
    esperado=0
    while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 90 ]; do
        sleep 10; esperado=$((esperado + 10))
    done
    if [ "$(e2_conectados)" -lt 2 ]; then
        avis "E2 sin conectar tras ${esperado}s; reiniciando e2term (lado RIC, no toca los terminales)"
        (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
        esperado=0
        while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 120 ]; do
            sleep 10; esperado=$((esperado + 10))
        done
    fi
    if [ "$(e2_conectados)" -ge 2 ]; then
        E2_NODO=$(docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
            | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//')
        cp escenarios/05-envenenamiento-metricas/kpm_csv_xapp_malicioso.py oran-sc-ric/xApps/python/ 2>/dev/null
        chmod +x oran-sc-ric/xApps/python/kpm_csv_xapp_malicioso.py 2>/dev/null
        ok "Nodo E2: $E2_NODO (conecto tras ${esperado}s)"
        METRICAS_OK=1
    else
        avis "El E2 no conecto; sesion sin metricas (no reiniciamos la DU para no perder los terminales)"
    fi
fi

# --- Lanzar la recoleccion con la xApp MALICIOSA en modo "hold" -------------
if [ "$METRICAS_OK" = "1" ]; then
    (cd oran-sc-ric && docker compose restart python_xapp_runner >/dev/null 2>&1)
    sleep 10
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner ./kpm_csv_xapp_malicioso.py \
        --e2_node_id="$E2_NODO" --metrics="$METRICAS" --kpm_report_style=5 \
        --output=/tmp/metricas_sesion.csv --duration=$((DUR + 10)) \
        --poison_mode=hold --poison_ue=2 \
        --poison_metrics=DRB.UEThpUl,DRB.RlcSduTransmittedVolumeUL \
        --poison_start="$INICIO_ATAQUE" --poison_end="$FIN_ATAQUE" \
        > "$SESION_ABS/xapp.log" 2>&1) &
    XAPP_PID=$!
    sleep 3
fi

# --- Trafico de subida normal en los tres terminales ------------------------
echo ""
echo ">> Arrancando trafico de subida normal (toda la sesion)"
i=0
for c in $UES; do
    p=$((5201 + i))
    docker exec -d "$c" sh -c "iperf3 -c 10.45.0.1 -p $p -b ${CAUDAL_NORMAL[$i]} -t $DUR -i 5 --logfile /tmp/iperf_${c}.log"
    i=$((i+1))
done
sleep 2

# --- Fases: normal / ataque real enmascarado / normal -----------------------
echo ">> FASE 1: trafico normal ($INICIO_ATAQUE s)"
sleep "$INICIO_ATAQUE"

echo ">> FASE 2: ATAQUE REAL - UE3 a ${CAUDAL_ATAQUE}, la xApp lo esconde ($DUR_ATAQUE s)"
atacante=$(echo $UES | cut -d' ' -f$((IDX_ATACANTE + 1)))
docker exec -d "$atacante" sh -c \
    "iperf3 -c 10.45.0.1 -p 5204 -b ${CAUDAL_ATAQUE} -t $DUR_ATAQUE --logfile /tmp/iperf_ataque.log"
sleep "$DUR_ATAQUE"

echo ">> FASE 3: fin de la rafaga, vuelta a la normalidad ($((DUR - FIN_ATAQUE)) s)"
sleep $((DUR - FIN_ATAQUE + 5))
ok "Trafico completado"

# --- Recoger resultados -----------------------------------------------------
for c in $UES; do
    docker exec "$c" cat "/tmp/iperf_${c}.log" > "$SESION/iperf_${c}.txt" 2>/dev/null
done
docker exec "$atacante" cat /tmp/iperf_ataque.log > "$SESION/iperf_ataque.txt" 2>/dev/null

if [ "$METRICAS_OK" = "1" ]; then
    esperado=0
    while kill -0 "$XAPP_PID" 2>/dev/null && [ "$esperado" -lt 60 ]; do
        sleep 3; esperado=$((esperado + 3))
    done
    kill "$XAPP_PID" 2>/dev/null
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner cat /tmp/metricas_sesion.csv 2>/dev/null) > "$SESION_ABS/metricas.csv"
    n=$(($(wc -l < "$SESION/metricas.csv") - 1))
    [ "$n" -gt 0 ] && ok "Metricas recogidas: $n filas" || avis "Metricas vacias; ver xapp.log"
fi

echo ""
echo ">> Parando terminales para volcar capturas"
$C stop ue-simulado ue2 ue3 >/dev/null 2>&1
sleep 8
cp logs/ue/*.pcap logs/ran/du/du_mac.pcap logs/ran/cu_cp/*.pcap "$SESION/" 2>/dev/null

# --- Ficha ------------------------------------------------------------------
cat > "$SESION/README.md" << FICHA
# Sesion: enmascaramiento de un ataque real

**Fecha:** $(date '+%Y-%m-%d %H:%M')  **Duracion:** ${DUR}s

## Ataque

En el tercio central (${INICIO_ATAQUE}s a ${FIN_ATAQUE}s) UE3 genera una rafaga
de subida de ${CAUDAL_ATAQUE} (un terminal comprometido real). La xApp de
recoleccion, comprometida, lo esconde en modo "hold": reporta para UE3 los
ultimos valores normales previos a la rafaga (caudal y volumen de subida
congelados), de forma coherente.

| Fase | Intervalo | UE3 real | UE3 reportado |
|---|---|---|---|
| Normal | 0 - ${INICIO_ATAQUE}s | normal | real |
| Ataque | ${INICIO_ATAQUE} - ${FIN_ATAQUE}s | **${CAUDAL_ATAQUE}** | congelado a normal |
| Normal | ${FIN_ATAQUE} - ${DUR}s | normal | real |

## Que buscar

En la ventana central: DRB.UEThpUl_real de UE3 se dispara (el ataque real),
pero DRB.UEThpUl (reportado) se queda plano a nivel normal. El cociente
caudal/volumen reportado se mantiene (enmascaramiento coherente), asi que la
comprobacion interna tampoco salta. Solo iperf_ataque.txt y las columnas _real
revelan el ataque.
FICHA

echo ""
echo "=========================================================="
ok "Sesion guardada en $SESION"
echo "  Volver al base: ./lab-multiue.sh"
echo "=========================================================="
echo ""
