#!/bin/bash
# =============================================================================
# Funciones comunes a los escenarios de ataque.
# Se carga con  source escenarios/_comun.sh  desde la raiz del repositorio
# (los ataque.sh hacen cd a la raiz antes de cargarlo).
#
# Aqui viven las piezas que antes estaban copiadas en cada escenario: los
# mensajes de color y la espera del E2. Tener una sola copia evita que un
# arreglo se quede aplicado en unos escenarios y en otros no, que es justo lo
# que paso con el reinicio de la DU: se corrigio en casi todos menos en el 01.
# =============================================================================

# --- Mensajes de color ------------------------------------------------------
VERDE='\033[0;32m'; AMAR='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
ok()   { echo -e "${VERDE}[OK]${NC} $1"; }
avis() { echo -e "${AMAR}[AVISO]${NC} $1"; }
err()  { echo -e "${ROJO}[FALLO]${NC} $1"; }

# --- Interfaz E2 ------------------------------------------------------------
# Numero de nodos E2 en estado CONNECTED segun el e2mgr del RIC.
e2_conectados() {
    docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
        | grep -o '"connectionStatus":"CONNECTED"' | wc -l
}

# Nombre (inventoryName) del primer nodo E2, p.ej. gnbd_999_070_00019b_0.
e2_nombre_nodo() {
    docker exec ric_e2mgr curl -s http://localhost:3800/v1/nodeb/states 2>/dev/null \
        | grep -oE '"inventoryName":"gnbd_[^"]*"' | head -1 | sed 's/.*:"//;s/"//'
}

# Espera PACIENTE a que el E2 de la DU conecte con el RIC.
#   uso: espera_e2 [min_nodos] [timeout_s]   (por defecto 2 nodos, 90 s)
# Clave: NUNCA se reinicia la DU, porque eso tumbaria las sesiones de los
# terminales y la sesion se quedaria sin datos. Si pasado el timeout no hay
# conexion, se reinicia solo e2term (lado RIC, que no toca los terminales) y se
# espera una segunda ventana. Devuelve 0 si al final hay al menos min_nodos
# conectados, distinto de 0 si no.
espera_e2() {
    local min="${1:-2}" timeout="${2:-90}" t=0
    echo ">> Esperando a que el E2 de la DU conecte con el RIC (sin tocar la DU)"
    while [ "$(e2_conectados)" -lt "$min" ] && [ "$t" -lt "$timeout" ]; do
        sleep 10; t=$((t + 10))
    done
    if [ "$(e2_conectados)" -lt "$min" ]; then
        avis "E2 sin conectar tras ${t}s; reiniciando e2term (lado RIC, no toca los terminales)"
        (cd oran-sc-ric && docker compose restart e2term >/dev/null 2>&1)
        t=0
        while [ "$(e2_conectados)" -lt "$min" ] && [ "$t" -lt 120 ]; do
            sleep 10; t=$((t + 10))
        done
    fi
    [ "$(e2_conectados)" -ge "$min" ]
}
