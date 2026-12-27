#!/bin/bash
# =============================================================================
# Levanta el gNB de UERANSIM para el escenario 06 (tormenta de senalizacion).
# El gNB habla NGAP directo con el AMF del Open5GS (sin radio). Su IP (10.0.0.41)
# esta fijada en ueransim-gnb.yaml, por eso el contenedor arranca con esa IP fija
# en la red del laboratorio. Hay que tenerlo levantado antes de lanzar la tormenta.
#
# Uso:  ./escenarios/06-senalizacion/levantar_gnb.sh
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

GNB_YAML="$PWD/escenarios/06-senalizacion/ueransim-gnb.yaml"

docker image inspect local/ueransim:latest >/dev/null 2>&1 || {
    echo "Falta la imagen local/ueransim:latest. Construyela con:"
    echo "  docker build -t local/ueransim:latest -f escenarios/06-senalizacion/Dockerfile.ueransim escenarios/06-senalizacion"
    exit 1; }

# Quitar un gNB de una tirada anterior (evita el error de nombre en uso)
docker rm -f ueransim-gnb >/dev/null 2>&1

docker run -d --name ueransim-gnb \
    --network tfg-openran-lab_oran_5g_net --ip 10.0.0.41 \
    --cap-add NET_ADMIN \
    -v "${GNB_YAML}:/ueransim/config/gnb.yaml:ro" \
    local/ueransim:latest ./build/nr-gnb -c config/gnb.yaml >/dev/null

echo "Esperando a que el gNB conecte con el AMF (NG Setup)..."
for i in $(seq 1 15); do
    if docker logs ueransim-gnb 2>&1 | grep -q "NG Setup procedure is successful"; then
        echo "[OK] gNB de UERANSIM conectado al AMF. Ya puedes lanzar la tormenta."
        exit 0
    fi
    sleep 2
done
echo "[AVISO] Aun no veo el 'NG Setup procedure is successful'."
echo "        Revisa:  docker logs ueransim-gnb"
