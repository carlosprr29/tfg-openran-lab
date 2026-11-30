#!/bin/bash
# =============================================================================
# Borra del Open5GS los suscriptores atacantes que da de alta
# provision_atacantes.sh (IMSI 999700000000100 .. 999700000000999), para dejar
# la base como antes del escenario 06 (solo los suscriptores de prueba reales).
#
# Uso:
#   ./escenarios/06-senalizacion/limpiar_atacantes.sh
# =============================================================================
set -uo pipefail

docker ps --format '{{.Names}}' | grep -q '^core-mongodb$' || {
    echo "ERROR: core-mongodb no esta levantado"; exit 1; }

docker exec -i core-mongodb mongosh open5gs --quiet <<'EOF'
var r = db.subscribers.deleteMany({imsi: {$gte: "999700000000100", $lte: "999700000000999"}});
print("Suscriptores atacantes borrados: " + r.deletedCount);
print("Suscriptores restantes: " + db.subscribers.countDocuments({}));
EOF
