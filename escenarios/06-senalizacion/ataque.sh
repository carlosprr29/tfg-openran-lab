#!/bin/bash
# =============================================================================
# Escenario 06 - Ataque de senalizacion (tormenta de registros)
# -----------------------------------------------------------------------------
# UE1 funciona como terminal legitimo, con trafico normal. UE2 y UE3 actuan como
# atacantes: durante el tercio central se reinician en bucle, y cada reinicio
# fuerza al nucleo a procesar un registro (RRC + autenticacion NAS + contexto).
# Es una tormenta de senalizacion en miniatura; con un botnet real serian miles
# de dispositivos, aqui son dos terminales ciclando.
#
# Se mide en dos planos:
#   - Plano de control: peticiones de registro en el log del AMF, por fase.
#   - Plano de RAN: metricas KPM de UE1 (el detector de siempre). La tesis del
#     escenario es que estas NO reflejan el ataque: es un hueco de cobertura.
#
# El intervalo de reinicio (segundo parametro) marca el ritmo. Por debajo de
# ~18 s el terminal no llega a pedir el registro antes del siguiente reinicio,
# asi que no conviene bajar mucho.
#
# Uso:
#   ./escenarios/06-senalizacion/ataque.sh            180 s, reinicio cada 20 s
#   ./escenarios/06-senalizacion/ataque.sh 180 25     reinicio cada 25 s
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."   # raiz del proyecto

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

DUR="${1:-180}"
INTERVALO="${2:-20}"            # segundos entre reinicios de cada atacante
C="docker compose -f docker-compose.yaml -f docker-compose.multiue.yml"
VICTIMA="ue-srsue"              # UE1, terminal legitimo
ATACANTES="ue-srsue2 ue-srsue3" # UE2 y UE3, atacantes
AMFLOG="logs/open5gs/amf.log"
METRICAS="DRB.UEThpDl,DRB.UEThpUl,DRB.RlcSduDelayDl,DRB.RlcDelayUl,DRB.RlcSduTransmittedVolumeDL,DRB.RlcSduTransmittedVolumeUL"

INICIO_ATAQUE=$((DUR / 3))
FIN_ATAQUE=$((2 * DUR / 3))
DUR_ATAQUE=$((FIN_ATAQUE - INICIO_ATAQUE))

SESION="data/escenarios/06-senalizacion-int${INTERVALO}-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"
E2_NODO=""

reg_count() { grep -ac "Registration request" "$AMFLOG" 2>/dev/null || echo 0; }

echo ""
echo "=========================================================="
echo "  Escenario 06 - Ataque de senalizacion"
echo "  Duracion: ${DUR}s  |  Tormenta: ${INICIO_ATAQUE}s -> ${FIN_ATAQUE}s"
echo "  Atacantes: $ATACANTES  (reinicio cada ${INTERVALO}s)"
echo "  Victima legitima: $VICTIMA"
echo "  Destino: $SESION"
echo "=========================================================="

# --- Comprobaciones ---------------------------------------------------------
echo ""
docker ps --format '{{.Names}}' | grep -q '^ran-du$' || {
    err "El laboratorio base no esta levantado. Ejecuta: ./start-lab.sh"; exit 1; }
docker ps --format '{{.Names}}' | grep -q '^ue-broker$' || {
    err "El broker no esta levantado. Ejecuta: ./lab-multiue.sh"; exit 1; }
[ -f "$AMFLOG" ] || { err "No encuentro $AMFLOG"; exit 1; }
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

# --- Servidor de trafico (para la victima) ----------------------------------
docker exec core-upf sh -c 'pkill iperf3 2>/dev/null; exit 0'; sleep 1
docker exec -d core-upf iperf3 -s -B 10.45.0.1 -p 5201
sleep 2
ok "Servidor de trafico en marcha"

# --- Interfaz E2 y xApp (metricas de RAN, para probar el hueco de cobertura) -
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
        avis "E2 sin conectar tras ${esperado}s; reiniciando e2term (lado RIC)"
        (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
        esperado=0
        while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 120 ]; do
            sleep 10; esperado=$((esperado + 10))
        done
    fi
    if [ "$(e2_conectados)" -ge 2 ]; then
        E2_NODO=$(docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
            | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//')
        cp xapp_ai/kpm_csv_xapp.py oran-sc-ric/xApps/python/ 2>/dev/null
        chmod +x oran-sc-ric/xApps/python/kpm_csv_xapp.py 2>/dev/null
        ok "Nodo E2: $E2_NODO (conecto tras ${esperado}s)"
        METRICAS_OK=1
    else
        avis "El E2 no conecto; sesion sin metricas de RAN"
    fi
fi

if [ "$METRICAS_OK" = "1" ]; then
    (cd oran-sc-ric && docker compose restart python_xapp_runner >/dev/null 2>&1)
    sleep 10
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner ./kpm_csv_xapp.py \
        --e2_node_id="$E2_NODO" --metrics="$METRICAS" --kpm_report_style=5 \
        --output=/tmp/metricas_sesion.csv --duration=$((DUR + 10)) \
        > "$SESION_ABS/xapp.log" 2>&1) &
    XAPP_PID=$!
    sleep 3
fi

# --- Trafico de la victima (UE1), toda la sesion ----------------------------
echo ""
echo ">> UE1 (victima) con trafico de subida normal"
docker exec -d "$VICTIMA" sh -c "iperf3 -c 10.45.0.1 -p 5201 -b 1M -t $DUR -i 5 --logfile /tmp/iperf_victima.log"
sleep 2

# --- Fases: normal / tormenta de registros / normal -------------------------
n0=$(reg_count)
echo ">> FASE 1: normal, sin ataque ($INICIO_ATAQUE s)"
sleep "$INICIO_ATAQUE"
n1=$(reg_count)

echo ">> FASE 2: TORMENTA - UE2 y UE3 se reinician en bucle ($DUR_ATAQUE s)"
fin=$(( $(date +%s) + DUR_ATAQUE ))
pids=""
for a in $ATACANTES; do
    ( while [ "$(date +%s)" -lt "$fin" ]; do
          docker restart "$a" >/dev/null 2>&1
          sleep "$INTERVALO"
      done ) &
    pids="$pids $!"
done
wait $pids
n2=$(reg_count)

echo ">> FASE 3: fin de la tormenta, vuelta a la normalidad ($((DUR - FIN_ATAQUE)) s)"
sleep $((DUR - FIN_ATAQUE + 5))
n3=$(reg_count)
ok "Ataque completado"

# --- Resultados del plano de control ----------------------------------------
reg_fase1=$((n1 - n0))
reg_fase2=$((n2 - n1))
reg_fase3=$((n3 - n2))
echo ""
echo "----- Peticiones de registro en el AMF (plano de control) -----"
printf "  FASE 1 (normal):   %s\n" "$reg_fase1"
printf "  FASE 2 (tormenta): %s\n" "$reg_fase2"
printf "  FASE 3 (normal):   %s\n" "$reg_fase3"

# --- Recoger metricas de RAN ------------------------------------------------
docker exec "$VICTIMA" cat /tmp/iperf_victima.log > "$SESION/iperf_victima.txt" 2>/dev/null
if [ "$METRICAS_OK" = "1" ]; then
    esperado=0
    while kill -0 "$XAPP_PID" 2>/dev/null && [ "$esperado" -lt 60 ]; do
        sleep 3; esperado=$((esperado + 3))
    done
    kill "$XAPP_PID" 2>/dev/null
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner cat /tmp/metricas_sesion.csv 2>/dev/null) > "$SESION_ABS/metricas.csv"
    n=$(($(wc -l < "$SESION/metricas.csv") - 1))
    [ "$n" -gt 0 ] && ok "Metricas de RAN recogidas: $n filas" || avis "Metricas vacias; ver xapp.log"
fi

# Guardar el recuento de registros en la ficha
cat > "$SESION/registros.txt" << REG
FASE1_normal   $reg_fase1
FASE2_tormenta $reg_fase2
FASE3_normal   $reg_fase3
REG

echo ""
echo ">> Parando terminales"
$C stop ue-simulado ue2 ue3 >/dev/null 2>&1
sleep 5

# --- Ficha ------------------------------------------------------------------
cat > "$SESION/README.md" << FICHA
# Sesion: ataque de senalizacion

**Fecha:** $(date '+%Y-%m-%d %H:%M')  **Duracion:** ${DUR}s

## Ataque

UE2 y UE3 se reinician en bucle (cada ${INTERVALO}s) durante el tercio central
(${INICIO_ATAQUE}s a ${FIN_ATAQUE}s), forzando registros repetidos en el nucleo.
UE1 mantiene trafico normal.

## Resultado

Peticiones de registro en el AMF por fase: normal ${reg_fase1}, tormenta
${reg_fase2}, normal ${reg_fase3}. La tormenta se ve en el plano de control
(log del AMF) pero NO en las metricas KPM de RAN de UE1, que es el hueco de
cobertura que ilustra el escenario.
FICHA

echo ""
echo "=========================================================="
ok "Sesion guardada en $SESION"
echo "  Volver al base: ./lab-multiue.sh"
echo "=========================================================="
echo ""
