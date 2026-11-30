#!/bin/bash
# =============================================================================
# Levanta el servidor Apache del laboratorio (escenario 07).
# Lo conecta a la red del laboratorio en 10.0.0.60, de modo que el terminal
# pueda alcanzarlo por su sesion PDU a traves del UPF.
#
# Uso:
#   ./escenarios/07-exhaucion-conexiones/levantar_servidor.sh
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

RED="tfg-openran-lab_oran_5g_net"
DIR="escenarios/07-exhaucion-conexiones"

echo ">> Construyendo la imagen del servidor Apache"
docker build -t local/apache-lab:latest -f "$DIR/Dockerfile.apache" "$DIR" || {
    echo "ERROR: fallo la construccion de la imagen"; exit 1; }

docker rm -f lab-apache >/dev/null 2>&1
docker run -d --name lab-apache --network "$RED" --ip 10.0.0.60 \
    local/apache-lab:latest >/dev/null || {
    echo "ERROR: no se pudo arrancar lab-apache"; exit 1; }

sleep 2
echo ">> Servidor levantado en http://10.0.0.60  (MPM prefork, MaxRequestWorkers=15)"
docker exec lab-apache curl -s -o /dev/null -w "   prueba local: HTTP %{http_code}\n" http://localhost/ 2>/dev/null \
    || echo "   (aun arrancando; espera unos segundos)"
