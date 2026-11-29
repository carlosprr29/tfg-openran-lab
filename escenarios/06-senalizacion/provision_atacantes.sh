#!/bin/bash
# =============================================================================
# Da de alta en el Open5GS los IMSIs de los terminales atacantes de UERANSIM.
# Clona el suscriptor de prueba (999700000000001) para el rango 100..(99+N),
# que es el que usa 'nr-ue -n N' a partir de supi imsi-999700000000100.
#
# Uso:
#   ./escenarios/06-senalizacion/provision_atacantes.sh [N]   (por defecto 100)
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

N="${1:-100}"
DESDE=100
HASTA=$((DESDE + N - 1))

docker exec -i core-mongodb mongosh open5gs --quiet <<EOF
var base = db.subscribers.findOne({imsi: "999700000000001"});
if (!base) { print("ERROR: no existe el suscriptor base 999700000000001"); quit(1); }

var docs = [];
for (var i = $DESDE; i <= $HASTA; i++) {
    var s = JSON.parse(JSON.stringify(base));
    delete s._id;
    s.imsi = "99970" + ("" + i).padStart(10, "0");
    docs.push(s);
}

// Partir de limpio por si se relanza
db.subscribers.deleteMany({imsi: {\$gte: "999700000000100", \$lte: "999700000000999"}});
db.subscribers.insertMany(docs);

print("Suscriptores atacantes dados de alta: " +
      db.subscribers.countDocuments({imsi: {\$gte: "999700000000100", \$lte: "999700000000999"}}));
EOF
