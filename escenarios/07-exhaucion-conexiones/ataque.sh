#!/bin/bash
# =============================================================================
# Escenario 07 - Exhaucion de conexiones (slowloris contra un servidor Apache)
# -----------------------------------------------------------------------------
# Un terminal comprometido (UE3) abre muchas conexiones HTTP contra el servidor
# de datos del laboratorio (Apache en 10.0.0.60) y las mantiene medio abiertas,
# agotando sus workers. Mientras dura el ataque, un terminal legitimo (UE1) no
# consigue cargar la pagina. El ataque gasta casi nada de ancho de banda, asi
# que el caudal del RAN no se mueve: un umbral de throughput no lo ve.
#
# El cliente, el atacante y la captura se lanzan como contenedores que comparten
# la pila de red del terminal (o del UPF). Asi el trafico va por el plano de
# datos 5G sin instalar herramientas dentro de srsUE ni del UPF. Las
# herramientas (curl, python3, tcpdump, slowloris) viven en local/apache-lab.
#
# Requisitos previos (una vez):
#   ./escenarios/07-exhaucion-conexiones/levantar_servidor.sh
#
# Uso:
#   ./escenarios/07-exhaucion-conexiones/ataque.sh            180 s, 200 conexiones
#   ./escenarios/07-exhaucion-conexiones/ataque.sh 180 400    180 s, 400 conexiones
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

DUR="${1:-180}"
N_SOCKETS="${2:-200}"
CARGA_FONDO="${3:-2M}"
SERVIDOR="10.0.0.60"
IMG="local/apache-lab:latest"
UE_LEGIT="ue-srsue"
UE_ATAC="ue-srsue3"
DIR="escenarios/07-exhaucion-conexiones"
METRICAS="DRB.UEThpDl,DRB.UEThpUl,DRB.RlcSduDelayDl,DRB.RlcDelayUl,DRB.RlcSduTransmittedVolumeDL,DRB.RlcSduTransmittedVolumeUL"

INICIO_ATAQUE=$((DUR / 3))
FIN_ATAQUE=$((2 * DUR / 3))

SESION="data/escenarios/07-exhaucion-${N_SOCKETS}conx-$(date +%Y%m%d-%H%M)"
SESION_ABS="$(pwd)/$SESION"
E2_NODO=""; METRICAS_OK=0

limpiar() { docker rm -f lab-cliente lab-atacante lab-captura >/dev/null 2>&1; }
trap limpiar EXIT

echo ""
echo "=========================================================="
echo "  Escenario 07 - Exhaucion de conexiones (slowloris)"
echo "  Duracion: ${DUR}s  |  Ataque: ${INICIO_ATAQUE}s -> ${FIN_ATAQUE}s"
echo "  Servidor: http://${SERVIDOR}  |  Conexiones del atacante: ${N_SOCKETS}"
echo "  Atacante: ${UE_ATAC}  |  Cliente legitimo: ${UE_LEGIT}"
echo "  Destino: $SESION"
echo "=========================================================="
echo ""

# --- Comprobaciones ---------------------------------------------------------
docker ps --format '{{.Names}}' | grep -q '^ran-du$' || { err "Laboratorio base sin levantar. Ejecuta: ./start-lab.sh"; exit 1; }
docker ps --format '{{.Names}}' | grep -q '^ue-broker$' || { err "Broker sin levantar. Ejecuta: ./lab-multiue.sh"; exit 1; }
docker ps --format '{{.Names}}' | grep -q '^lab-apache$' || { err "Servidor Apache sin levantar. Ejecuta: $DIR/levantar_servidor.sh"; exit 1; }
docker image inspect "$IMG" >/dev/null 2>&1 || { err "Falta la imagen $IMG. Ejecuta: $DIR/levantar_servidor.sh"; exit 1; }
ok "Laboratorio base, broker y servidor Apache levantados"
mkdir -p "$SESION"
limpiar

# --- Reenvio en el UPF ------------------------------------------------------
"./$DIR/habilitar_salida_upf.sh" || avis "El reenvio del UPF no quedo confirmado; sigo y lo valido con el chequeo HTTP"

# --- Ruta de retorno en el servidor (para no depender del MASQUERADE) -------
UPF_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' core-upf 2>/dev/null | awk '{print $1}')
if [ -n "$UPF_IP" ]; then
    docker exec lab-apache ip route replace 10.45.0.0/16 via "$UPF_IP" 2>/dev/null \
        && ok "Servidor: ruta de retorno a 10.45.0.0/16 via UPF ($UPF_IP)" \
        || avis "No se pudo fijar la ruta de retorno en el servidor"
else
    avis "No pude averiguar la IP del UPF en la red del laboratorio"
fi

# --- Ruta del terminal al servidor (por el tun del plano de datos) ----------
ruta_ue() {
    local ue="$1" iface
    iface=$(docker exec "$ue" sh -c "ip -o -4 addr show | awk '/10\.45\./{print \$2; exit}'" 2>/dev/null)
    [ -z "$iface" ] && { err "$ue sin IP de plano de datos (10.45.x). Sesion PDU no activa?"; return 1; }
    docker exec "$ue" ip route replace "${SERVIDOR}/32" dev "$iface" 2>/dev/null
    echo "   $ue: ruta a $SERVIDOR por $iface"
}
echo ">> Preparando rutas de los terminales"
ruta_ue "$UE_LEGIT" || exit 1
ruta_ue "$UE_ATAC"  || exit 1
ok "Rutas listas"

# --- Chequeo: el cliente legitimo alcanza el servidor -----------------------
code=$(docker run --rm --network "container:${UE_LEGIT}" "$IMG" \
         curl -s -o /dev/null -w '%{http_code}' -m 8 "http://${SERVIDOR}/" 2>/dev/null)
if [ "$code" = "200" ]; then
    ok "El cliente legitimo alcanza el servidor (HTTP $code)"
else
    err "El cliente legitimo NO alcanza el servidor (respuesta '$code')."
    echo "   Revisa: ip_forward del UPF (=1), ruta de retorno del servidor y sesion PDU de $UE_LEGIT."
    echo "   Prueba manual: docker run --rm --network container:${UE_LEGIT} $IMG curl -v -m8 http://${SERVIDOR}/"
    exit 1
fi

# --- Captura en el UPF (contenedor lateral que comparte su red) -------------
docker run -d --name lab-captura --network "container:core-upf" \
    --cap-add NET_RAW --cap-add NET_ADMIN -v "$SESION_ABS":/out "$IMG" \
    tcpdump -i ogstun -w /out/slowloris.pcap tcp port 80 >/dev/null 2>&1 \
    && ok "Captura en marcha (ogstun, tcp puerto 80)" \
    || avis "No se pudo arrancar la captura"
sleep 1

# --- Interfaz E2 y KPM (para demostrar que el caudal no se mueve) -----------
e2_conectados() { docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null | grep -o '"connectionStatus":"CONNECTED"' | wc -l; }
if docker ps --format '{{.Names}}' | grep -q '^ric_e2mgr$'; then
    echo ">> Esperando a que el E2 de la DU conecte con el RIC (sin tocar la DU)"
    esperado=0
    while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 90 ]; do sleep 10; esperado=$((esperado + 10)); done
    if [ "$(e2_conectados)" -lt 2 ]; then
        avis "E2 sin conectar; reiniciando e2term (lado RIC, no toca los terminales)"
        (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
        esperado=0
        while [ "$(e2_conectados)" -lt 2 ] && [ "$esperado" -lt 120 ]; do sleep 10; esperado=$((esperado + 10)); done
    fi
    if [ "$(e2_conectados)" -ge 2 ]; then
        E2_NODO=$(docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//')
        ok "Nodo E2: $E2_NODO"; METRICAS_OK=1
    else
        avis "El E2 no conecto; la sesion seguira sin metricas KPM"
    fi
fi
if [ "$METRICAS_OK" = "1" ] && [ -f oran-sc-ric/xApps/python/kpm_csv_xapp.py ]; then
    (cd oran-sc-ric && docker compose restart python_xapp_runner >/dev/null 2>&1); sleep 10
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner ./kpm_csv_xapp.py \
        --e2_node_id="$E2_NODO" --metrics="$METRICAS" --kpm_report_style=5 \
        --output=/tmp/metricas_sesion.csv --duration=$((DUR + 10)) \
        > "$SESION_ABS/xapp.log" 2>&1) &
    XAPP_PID=$!; sleep 3
else
    [ "$METRICAS_OK" = "1" ] && avis "No encuentro kpm_csv_xapp.py; sesion sin KPM"
    METRICAS_OK=0
fi

# --- Trafico de fondo de la red (UE1 y UE2, iperf ya esta en srsUE) ----------
docker exec core-upf sh -c 'pkill iperf3 2>/dev/null; exit 0'; sleep 1
for p in 5201 5202; do docker exec -d core-upf iperf3 -s -B 10.45.0.1 -p $p; done
sleep 2
docker exec -d "$UE_LEGIT" sh -c "iperf3 -c 10.45.0.1 -p 5201 -R -b ${CARGA_FONDO} -t $DUR -i 5 --logfile /tmp/iperf_ue1.log"
docker exec -d ue-srsue2    sh -c "iperf3 -c 10.45.0.1 -p 5202 -R -b ${CARGA_FONDO} -t $DUR -i 5 --logfile /tmp/iperf_ue2.log"
ok "Trafico de fondo en marcha (UE1 y UE2, ${CARGA_FONDO})"

# --- Cliente legitimo: sonda periodica (contenedor lateral en la red de UE1) -
docker run -d --name lab-cliente --network "container:${UE_LEGIT}" -v "$SESION_ABS":/out "$IMG" \
    sh -c 'while true; do r=$(curl -s -o /dev/null -w "%{http_code} %{time_total}" -m 8 http://'"${SERVIDOR}"'/ 2>/dev/null); echo "$(date +%s) ${r:-000 0}" >> /out/latencia_legitimo.log; sleep 5; done' >/dev/null 2>&1
ok "Sonda del cliente legitimo en marcha"

# --- Muestreo de workers de Apache ------------------------------------------
( while :; do
      line=$(docker exec lab-apache curl -s http://localhost/server-status?auto 2>/dev/null)
      busy=$(echo "$line" | awk -F': ' '/^BusyWorkers/{print $2}')
      idle=$(echo "$line" | awk -F': ' '/^IdleWorkers/{print $2}')
      echo "$(date +%s) ${busy:-?} ${idle:-?}"
      sleep 3
  done ) >> "$SESION_ABS/apache_workers.log" &
WRK_PID=$!

# --- Fases ------------------------------------------------------------------
echo ""
echo ">> FASE 1: red normal, el cliente carga la pagina ($INICIO_ATAQUE s)"
sleep "$INICIO_ATAQUE"

echo ">> FASE 2: UE3 lanza slowloris con ${N_SOCKETS} conexiones ($((FIN_ATAQUE - INICIO_ATAQUE)) s)"
INICIO_ABS=$(date +%s)
docker rm -f lab-atacante >/dev/null 2>&1
docker run -d --name lab-atacante --network "container:${UE_ATAC}" "$IMG" \
    python3 /slowloris.py "$SERVIDOR" -n "$N_SOCKETS" -i 10 -t $((FIN_ATAQUE - INICIO_ATAQUE + 5)) >/dev/null 2>&1
sleep $((FIN_ATAQUE - INICIO_ATAQUE))
FIN_ABS=$(date +%s)

echo ">> FASE 3: el atacante para, el cliente vuelve a cargar ($((DUR - FIN_ATAQUE)) s)"
docker logs lab-atacante > "$SESION/slowloris.txt" 2>&1
docker rm -f lab-atacante >/dev/null 2>&1
sleep $((DUR - FIN_ATAQUE + 5))
ok "Sesion completada"

# --- Parar muestreadores, captura y sonda -----------------------------------
kill "$WRK_PID" 2>/dev/null
docker rm -f lab-cliente >/dev/null 2>&1
docker stop lab-captura >/dev/null 2>&1; docker rm lab-captura >/dev/null 2>&1   # SIGTERM: tcpdump vuelca el buffer
docker exec "$UE_LEGIT" cat /tmp/iperf_ue1.log > "$SESION/iperf_ue1.txt" 2>/dev/null
docker exec ue-srsue2    cat /tmp/iperf_ue2.log > "$SESION/iperf_ue2.txt" 2>/dev/null

if [ "$METRICAS_OK" = "1" ]; then
    esperado=0
    while kill -0 "${XAPP_PID:-0}" 2>/dev/null && [ "$esperado" -lt 60 ]; do sleep 3; esperado=$((esperado + 3)); done
    kill "${XAPP_PID:-0}" 2>/dev/null
    (cd oran-sc-ric && docker compose exec -T python_xapp_runner cat /tmp/metricas_sesion.csv 2>/dev/null) > "$SESION_ABS/metricas.csv"
    n=$(($(wc -l < "$SESION/metricas.csv" 2>/dev/null || echo 1) - 1))
    [ "$n" -gt 0 ] && ok "KPM recogidas: $n filas" || avis "KPM vacias; ver xapp.log"
fi

# --- Resumen rapido ---------------------------------------------------------
echo ""
echo "----- Resumen -----"
awk -v i="$INICIO_ABS" -v f="$FIN_ABS" '
    { fase = ($1<i?"normal ":($1<f?"ATAQUE ":"normal ")); tot[fase]++;
      if ($2=="200") exito[fase]++; }
    END { for (p in tot) printf "  cliente %s: %d intentos, %d con exito (HTTP 200)\n", p, tot[p], exito[p]+0 }
' "$SESION/latencia_legitimo.log" 2>/dev/null
pico=$(awk '$2 ~ /^[0-9]+$/ {if($2>m)m=$2} END{print m+0}' "$SESION/apache_workers.log" 2>/dev/null)
echo "  Apache: pico de workers ocupados = ${pico:-?} (limite MaxRequestWorkers=15)"
echo "-------------------"

# --- Ficha ------------------------------------------------------------------
cat > "$SESION/README.md" << FICHA
# Sesion: exhaucion de conexiones (slowloris)

**Fecha:** $(date '+%Y-%m-%d %H:%M')  **Duracion:** ${DUR}s
**t0 (epoch):** $(date +%s)  **ataque:** $INICIO_ABS -> $FIN_ABS

## Ataque

UE3 (${UE_ATAC}) mantiene ${N_SOCKETS} conexiones HTTP medio abiertas contra el
servidor Apache (${SERVIDOR}) durante el tercio central. Cada conexion ocupa un
worker (MPM prefork, MaxRequestWorkers=15), de modo que el servidor se queda sin
capacidad para el cliente legitimo (${UE_LEGIT}).

| Fase | Intervalo | Que pasa |
|---|---|---|
| Normal | 0 - ${INICIO_ATAQUE}s | UE1 carga la pagina sin problema |
| Ataque | ${INICIO_ATAQUE} - ${FIN_ATAQUE}s | UE3 agota los workers; UE1 no carga |
| Normal | ${FIN_ATAQUE} - ${DUR}s | UE3 para; UE1 vuelve a cargar |

## Ficheros

- slowloris.pcap: captura en ogstun (abrir en Wireshark). Filtro: \`tcp.port==80\`.
  Follow TCP Stream de una conexion del atacante: se ve la peticion sin terminar.
- latencia_legitimo.log: epoch, codigo HTTP, tiempo (s) del cliente legitimo.
  En el ataque el codigo pasa a 000 (timeout).
- apache_workers.log: epoch, workers ocupados, workers libres. En el ataque los
  ocupados llegan al limite (15).
- metricas.csv: KPM del RAN. El caudal (DRB.UEThpDl/Ul) no sube durante el ataque.
- iperf_ue1/ue2.txt, slowloris.txt: trafico de fondo y log del atacante.
FICHA

echo ""
echo "=========================================================="
ok "Sesion guardada en $SESION"
echo "  Abre slowloris.pcap en Wireshark (filtro tcp.port==80)."
echo "=========================================================="
echo ""
