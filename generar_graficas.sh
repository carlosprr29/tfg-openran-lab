#!/bin/bash
# =============================================================================
# generar_graficas.sh - Regenera las graficas de un escenario
# -----------------------------------------------------------------------------
# Lee los datos que dejo el ataque en data/escenarios/ y dibuja las graficas,
# igual que hacia el escenario 01 al terminar su ataque.sh. No levanta el
# laboratorio: solo usa los CSV de metricas ya grabados.
#
# Uso:
#   ./generar_graficas.sh <NN> [sesion]
#
#   NN     = escenario:  01  04  05  05m  06  07  08  09
#            (05 = envenenamiento scale, 05m = enmascaramiento hold)
#   sesion = carpeta concreta en data/escenarios/. Si no se pone, coge la
#            sesion mas reciente de ese escenario.
#
# Ejemplos:
#   ./generar_graficas.sh 01            graficas del 01 con la ultima sesion
#   ./generar_graficas.sh 04            series del jamming
#   ./generar_graficas.sh 09            figura de resultado de la xApp
#
# Coloca este script, junto con graficas.py, curva_intensidad.py y
# plot_resultado_09.py, en la raiz del repo.
# =============================================================================
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"   # raiz del repo

AMAR='\033[1;33m'; VERDE='\033[0;32m'; ROJO='\033[0;31m'; NC='\033[0m'

NN="${1:-}"
if [ -z "$NN" ]; then
    echo "Uso: ./generar_graficas.sh <NN> [sesion]"
    echo "  NN: 01  04  05  05m  06  07  08  09"
    exit 1
fi

# Localiza un script de Python en los sitios habituales del repo.
pyscript() {
    for p in "./$1" "graficas/$1" "escenarios/01-ue-comprometido/$1"; do
        [ -f "$p" ] && { echo "$p"; return 0; }
    done
    return 1
}
GRAF=$(pyscript graficas.py)         || { echo -e "${ROJO}Falta graficas.py${NC}"; exit 1; }
CURVA=$(pyscript curva_intensidad.py) || true
RES09=$(pyscript plot_resultado_09.py) || true

# Sesion base (trafico normal) para las comparativas.
BASE=$(ls -d data/capturas/*holgado 2>/dev/null | head -1)

# Ultima sesion que casa con un prefijo de data/escenarios/.
ultima() { ls -d data/escenarios/"$1"-* 2>/dev/null | sort | tail -1; }

# Series temporales de una sesion (+ comparativa con la base si existe).
series() {
    local ses="$1"
    if [ -z "$ses" ] || [ ! -d "$ses" ]; then
        echo -e "${ROJO}No encuentro la sesion en data/escenarios/.${NC}"
        echo "   Corre antes el ataque del escenario, o pasa la carpeta a mano."
        return 1
    fi
    echo -e "${VERDE}>> series temporales de${NC} $ses"
    python3 "$GRAF" "$ses"
    if [ -n "$BASE" ]; then
        echo -e "${VERDE}>> comparativa normal vs ataque${NC}"
        python3 "$GRAF" --comparar "$BASE" "$ses"
    else
        echo -e "${AMAR}   (sin sesion base en data/capturas/*holgado, salto la comparativa)${NC}"
    fi
}

SES="${2:-}"

case "$NN" in
  01)
    series "${SES:-$(ultima 01-ue-comprometido)}"
    if [ -n "$CURVA" ]; then
        echo -e "${VERDE}>> curva de detectabilidad${NC}"
        python3 "$CURVA" 01-ue-comprometido 2 DRB.UEThpUl
    fi
    ;;
  04) series "${SES:-$(ultima 04-jamming-dl)}"
      echo -e "${AMAR}Nota: la curva del 04 (eje = nivel de ruido) usaba un script propio que no se guardo.${NC}" ;;
  05) series "${SES:-$(ultima 05-envenenamiento)}"
      echo -e "${AMAR}Nota: la curva del 05 (factor de veneno) usaba un script propio que no se guardo.${NC}" ;;
  05m) series "${SES:-$(ultima 05-enmascaramiento)}"
      echo -e "${AMAR}Nota: la curva del enmascaramiento usaba un script propio que no se guardo.${NC}" ;;
  06) series "${SES:-$(ultima 06-senalizacion)}"
      echo -e "${AMAR}Nota: la curva del 06 (eje = intervalo/nº atacantes) usaba un script propio que no se guardo.${NC}" ;;
  07) series "${SES:-$(ultima 07-exhaucion)}"
      echo -e "${AMAR}Nota: el barrido del 07 (eje = nº de conexiones) y las capturas de Wireshark no salen de este script.${NC}" ;;
  08) series "${SES:-$(ultima 08-agotamiento)}"
      echo -e "${AMAR}Nota: la figura de resultado del 08 era de una sola ejecucion; su script no se guardo.${NC}" ;;
  09)
    if [ -n "$RES09" ]; then
        echo -e "${VERDE}>> figura de resultado de la xApp maliciosa${NC}"
        python3 "$RES09"
    else
        echo -e "${ROJO}Falta plot_resultado_09.py${NC}"
    fi
    ;;
  *)
    echo -e "${ROJO}Escenario '$NN' no reconocido.${NC} Usa: 01 04 05 05m 06 07 08 09"
    exit 1 ;;
esac

echo -e "${VERDE}Listo.${NC} Las graficas quedan junto a la sesion (carpeta graficas/) o donde escriba cada script."
