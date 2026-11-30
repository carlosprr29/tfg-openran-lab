#!/bin/bash
# =============================================================================
# Escenario 07 - Barrido de intensidad del slowloris.
# Para varios numeros de conexiones, lanza una rafaga corta y mide si el cliente
# legitimo sigue recibiendo servicio y a cuantos workers llega Apache. Sirve
# para encontrar el umbral a partir del cual el servicio cae (la hipotesis es
# ~15, el MaxRequestWorkers), y mostrar lo pocas conexiones que hacen falta.
#
# Requiere lo mismo que ataque.sh (lab base, broker, servidor Apache levantado).
#
# Uso:
#   ./escenarios/07-exhaucion-conexiones/barrido.sh
#   ./escenarios/07-exhaucion-conexiones/barrido.sh "5 10 15 20 30 50 100"
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok(){ echo -e "${VERDE}[OK]${NC} $1"; }; avis(){ echo -e "${AMAR}[AVISO]${NC} $1"; }; err(){ echo -e "${ROJO}[FALLO]${NC} $1"; }

NIVELES="${1:-5 10 13 15 20 30 50}"
SERVIDOR="10.0.0.60"
IMG="local/apache-lab:latest"
UE_LEGIT="ue-srsue"
UE_ATAC="ue-srsue3"
DIR="escenarios/07-exhaucion-conexiones"
RAFAGA=32          # s de slowloris por nivel
N_SONDAS=10        # sondas del cliente por nivel

SESION="data/escenarios/07-barrido-$(date +%Y%m%d-%H%M)"
mkdir -p "$SESION"
CSV="$SESION/barrido.csv"
echo "conexiones,sondas,exito,exito_pct,workers_pico" > "$CSV"

limpiar(){ docker rm -f lab-atacante-b >/dev/null 2>&1; }
trap limpiar EXIT

# --- Comprobaciones + preparacion (idempotente) -----------------------------
docker ps --format '{{.Names}}' | grep -q '^lab-apache$' || { err "Servidor Apache sin levantar. Ejecuta: $DIR/levantar_servidor.sh"; exit 1; }
"./$DIR/habilitar_salida_upf.sh" >/dev/null 2>&1 || true
for ue in "$UE_LEGIT" "$UE_ATAC"; do
    iface=$(docker exec "$ue" sh -c "ip -o -4 addr show | awk '/10\.45\./{print \$2; exit}'" 2>/dev/null)
    [ -z "$iface" ] && { err "$ue sin IP de plano de datos. Sesion PDU activa?"; exit 1; }
    docker exec "$ue" ip route replace "${SERVIDOR}/32" dev "$iface" 2>/dev/null
done
code=$(docker run --rm --network "container:${UE_LEGIT}" "$IMG" curl -s -o /dev/null -w '%{http_code}' -m 6 "http://${SERVIDOR}/" 2>/dev/null)
[ "$code" = "200" ] || { err "El cliente no alcanza el servidor (resp '$code'). Revisa el reenvio del UPF."; exit 1; }
ok "Cliente alcanza el servidor; empiezo el barrido: $NIVELES"

sondar_cliente() { docker run --rm --network "container:${UE_LEGIT}" "$IMG" curl -s -o /dev/null -w '%{http_code}' -m 4 "http://${SERVIDOR}/" 2>/dev/null; }
workers() { docker exec lab-apache curl -s http://localhost/server-status?auto 2>/dev/null | awk -F': ' '/^BusyWorkers/{print $2}'; }

echo ""
printf "  %-11s %-8s %-10s %s\n" "conexiones" "exito" "exito_%%" "workers_pico"
for N in $NIVELES; do
    docker rm -f lab-atacante-b >/dev/null 2>&1
    docker run -d --name lab-atacante-b --network "container:${UE_ATAC}" "$IMG" \
        python3 /slowloris.py "$SERVIDOR" -n "$N" -i 5 -t "$RAFAGA" >/dev/null 2>&1
    sleep 6   # dar tiempo a que ocupe los workers

    exito=0; pico=0
    for s in $(seq 1 "$N_SONDAS"); do
        c=$(sondar_cliente); [ "$c" = "200" ] && exito=$((exito+1))
        w=$(workers); [ -n "$w" ] && [ "$w" -gt "$pico" ] 2>/dev/null && pico=$w
        sleep 2
    done
    docker rm -f lab-atacante-b >/dev/null 2>&1

    pct=$(awk "BEGIN{printf \"%.0f\", 100*$exito/$N_SONDAS}")
    printf "  %-11s %-8s %-10s %s\n" "$N" "$exito/$N_SONDAS" "${pct}%" "$pico"
    echo "$N,$N_SONDAS,$exito,$pct,$pico" >> "$CSV"
    sleep 6   # recuperacion entre niveles
done

echo ""
ok "Barrido guardado en $CSV"
echo "  Pasame ese fichero (o esta tabla) para trazar la curva."
