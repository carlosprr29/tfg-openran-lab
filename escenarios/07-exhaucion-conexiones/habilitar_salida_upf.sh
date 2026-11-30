#!/bin/bash
# =============================================================================
# Prepara el UPF para que los terminales (10.45.0.0/16) alcancen el servidor de
# datos (10.0.0.60). Dos cosas:
#   - ip_forward: intenta activarlo; si /proc es de solo lectura, comprueba que
#     ya este a 1 (lo normal, porque el UPF ya enruta el plano de usuario).
#   - MASQUERADE: lo anade si hay iptables. No es imprescindible: el ataque.sh
#     ademas fija una ruta de retorno en el servidor, que cubre el mismo caso.
#
# Uso:
#   ./escenarios/07-exhaucion-conexiones/habilitar_salida_upf.sh
# =============================================================================
set -uo pipefail

docker ps --format '{{.Names}}' | grep -q '^core-upf$' || {
    echo "ERROR: core-upf no esta levantado"; exit 1; }

# ip_forward
docker exec core-upf sh -c 'sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true'
val=$(docker exec core-upf cat /proc/sys/net/ipv4/ip_forward 2>/dev/null | tr -d '[:space:]')
if [ "$val" = "1" ]; then
    echo ">> UPF: ip_forward activo (=1)"
else
    echo ">> AVISO: ip_forward='$val' en el UPF y no se pudo cambiar (solo lectura)."
    echo "   Si el cliente no alcanza el servidor, arranca el UPF con --sysctl net.ipv4.ip_forward=1."
fi

# MASQUERADE (opcional)
docker exec core-upf sh -c '
    command -v iptables >/dev/null 2>&1 || exit 0
    iptables -t nat -C POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE 2>/dev/null \
        || iptables -t nat -A POSTROUTING -s 10.45.0.0/16 ! -o ogstun -j MASQUERADE 2>/dev/null
' && echo ">> UPF: MASQUERADE para 10.45.0.0/16 (si habia iptables)" || true

exit 0
