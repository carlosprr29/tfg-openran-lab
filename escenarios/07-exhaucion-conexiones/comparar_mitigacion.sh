#!/bin/bash
# =============================================================================
# Escenario 07 - Slowloris con y sin la defensa de Apache (mod_reqtimeout).
# Lanza el mismo barrido en dos condiciones:
#   - sin mod_reqtimeout: la vulnerabilidad cruda. El cliente deberia caer a 0
#     en cuanto el atacante pasa de ~15 conexiones (agota los 15 workers).
#   - con mod_reqtimeout (por defecto en Apache 2.4 de Ubuntu): la defensa mata
#     las conexiones demasiado lentas, asi que el servicio apenas se degrada.
#
# El contraste entre las dos curvas es el resultado central del escenario:
# el ataque funciona, pero las defensas por defecto del servidor lo frenan.
#
# Requiere lab base, broker y servidor Apache levantado.
#
# Uso:
#   ./escenarios/07-exhaucion-conexiones/comparar_mitigacion.sh
#   ./escenarios/07-exhaucion-conexiones/comparar_mitigacion.sh "10 15 20 30 50"
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok(){ echo -e "${VERDE}[OK]${NC} $1"; }; avis(){ echo -e "${AMAR}[AVISO]${NC} $1"; }; err(){ echo -e "${ROJO}[FALLO]${NC} $1"; }

NIVELES="${1:-10 13 15 20 30 50}"
SERVIDOR="10.0.0.60"
IMG="local/apache-lab:latest"
UE_LEGIT="ue-srsue"
UE_ATAC="ue-srsue3"
DIR="escenarios/07-exhaucion-conexiones"
RAFAGA=26
N_SONDAS=8

SESION="data/escenarios/07-mitigacion-$(date +%Y%m%d-%H%M)"
mkdir -p "$SESION"
CSV="$SESION/comparar_mitigacion.csv"
echo "mod_reqtimeout,conexiones,sondas,exito,exito_pct,workers_pico" > "$CSV"

limpiar(){ docker rm -f lab-atacante-m >/dev/null 2>&1; }
trap 'limpiar; docker exec lab-apache a2enmod reqtimeout >/dev/null 2>&1; docker exec lab-apache apachectl -k graceful >/dev/null 2>&1' EXIT

# --- Preparacion ------------------------------------------------------------
docker ps --format '{{.Names}}' | grep -q '^lab-apache$' || { err "Servidor Apache sin levantar. Ejecuta: $DIR/levantar_servidor.sh"; exit 1; }
"./$DIR/habilitar_salida_upf.sh" >/dev/null 2>&1 || true
for ue in "$UE_LEGIT" "$UE_ATAC"; do
    iface=$(docker exec "$ue" sh -c "ip -o -4 addr show | awk '/10\.45\./{print \$2; exit}'" 2>/dev/null)
    [ -z "$iface" ] && { err "$ue sin IP de plano de datos. Sesion PDU activa?"; exit 1; }
    docker exec "$ue" ip route replace "${SERVIDOR}/32" dev "$iface" 2>/dev/null
done
code=$(docker run --rm --network "container:${UE_LEGIT}" "$IMG" curl -s -o /dev/null -w '%{http_code}' -m 6 "http://${SERVIDOR}/" 2>/dev/null)
[ "$code" = "200" ] || { err "El cliente no alcanza el servidor (resp '$code')."; exit 1; }
estado=$(docker exec lab-apache apachectl -M 2>/dev/null | grep -c reqtimeout)
ok "Cliente alcanza el servidor. mod_reqtimeout actualmente $([ "$estado" -gt 0 ] && echo activo || echo inactivo)."

sondar() { docker run --rm --network "container:${UE_LEGIT}" "$IMG" curl -s -o /dev/null -w '%{http_code}' -m 4 "http://${SERVIDOR}/" 2>/dev/null; }
workers() { docker exec lab-apache curl -s http://localhost/server-status?auto 2>/dev/null | awk -F': ' '/^BusyWorkers/{print $2}'; }

correr_nivel() {   # $1 = N ; imprime "exito pico"
    local N="$1" exito=0 pico=0 c w
    docker rm -f lab-atacante-m >/dev/null 2>&1
    docker run -d --name lab-atacante-m --network "container:${UE_ATAC}" "$IMG" \
        python3 /slowloris.py "$SERVIDOR" -n "$N" -i 5 -t "$RAFAGA" >/dev/null 2>&1
    sleep 6
    for s in $(seq 1 "$N_SONDAS"); do
        c=$(sondar); [ "$c" = "200" ] && exito=$((exito+1))
        w=$(workers); [ -n "$w" ] && [ "$w" -gt "$pico" ] 2>/dev/null && pico=$w
        sleep 2
    done
    docker rm -f lab-atacante-m >/dev/null 2>&1
    sleep 5
    echo "$exito $pico"
}

for modo in sin con; do
    if [ "$modo" = "sin" ]; then
        docker exec lab-apache a2dismod reqtimeout >/dev/null 2>&1
    else
        docker exec lab-apache a2enmod reqtimeout >/dev/null 2>&1
    fi
    docker exec lab-apache apachectl -k graceful >/dev/null 2>&1; sleep 3
    echo ""
    echo ">>> mod_reqtimeout: $modo defensa"
    printf "  %-11s %-8s %-9s %s\n" "conexiones" "exito" "exito_%%" "workers_pico"
    for N in $NIVELES; do
        read -r exito pico < <(correr_nivel "$N")
        pct=$(awk "BEGIN{printf \"%.0f\", 100*$exito/$N_SONDAS}")
        printf "  %-11s %-8s %-9s %s\n" "$N" "$exito/$N_SONDAS" "${pct}%" "$pico"
        echo "$modo,$N,$N_SONDAS,$exito,$pct,$pico" >> "$CSV"
    done
done

echo ""
ok "Comparacion guardada en $CSV"
echo "  Pasame ese CSV (o las dos tablas) para trazar la curva con y sin defensa."
