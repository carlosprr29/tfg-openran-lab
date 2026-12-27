#!/usr/bin/env python3
# Detector de slowloris (escenario 07), a partir de los logs del servidor.
# El slowloris no se ve en el ancho de banda (gasta poquisimo); se ve en que
# agota las conexiones del servidor. Usamos dos senales que se corroboran:
#   1. Agotamiento de recursos: los workers de Apache se saturan (los ocupados
#      se disparan y los libres caen a 0).
#   2. Denegacion de servicio: las peticiones legitimas dejan de ser atendidas
#      (codigo 000 = timeout) en vez del 200 normal.
# Es una regla sencilla, no machine learning: con una senal tan clara no hace
# falta mas (la literatura usa Random Forest cuando hay un dataset grande de
# flujos tipo CIC-IDS2017; aqui con una sesion basta la regla).
#
# Ejecutar:  python3 detector_slowloris.py   (desde cualquier sitio)

import glob, os

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")

# localizar la sesion del slowloris
sesiones = glob.glob(os.path.join(ESCEN, "07-exhaucion-*", "apache_workers.log"))
if not sesiones:
    raise SystemExit("No encuentro la sesion 07-exhaucion-* con apache_workers.log")
S = os.path.dirname(sesiones[0])

def fase(rel):
    if rel < 55: return "normal"
    if 60 <= rel <= 120: return "ataque"
    return "otro"

# --- 1. Workers: aprender el nivel normal y ver la saturacion ---------------
w = [l.split() for l in open(os.path.join(S, "apache_workers.log")) if l.strip()]
w = [(int(a), int(b), int(c)) for a, b, c in w]     # epoch, ocupados, libres
t0 = w[0][0]
busy_normal = [b for e, b, _ in w if fase(e - t0) == "normal"]
umbral = max(busy_normal) * 2 if busy_normal else 2  # saturacion = doble del peor normal

print("Senal 1 - workers de Apache:")
for f in ("normal", "ataque"):
    bz = [b for e, b, _ in w if fase(e - t0) == f]
    idl = [c for e, _, c in w if fase(e - t0) == f]
    if not bz:
        continue
    sat = sum(1 for b in bz if b > umbral)
    print(f"  {f}: ocupados {min(bz)}..{max(bz)}, libres {min(idl)}..{max(idl)}"
          f"  -> {sat}/{len(bz)} muestras saturadas (umbral > {umbral})")

# --- 2. Latencia legitima: timeouts (codigo != 200) -------------------------
L = [l.split() for l in open(os.path.join(S, "latencia_legitimo.log")) if l.strip()]
te = int(L[0][0])

print("\nSenal 2 - peticiones legitimas (timeout = codigo distinto de 200):")
for f in ("normal", "ataque"):
    sel = [x for x in L if fase(int(x[0]) - te) == f]
    if not sel:
        continue
    fallos = sum(1 for x in sel if x[1] != "200")
    print(f"  {f}: {fallos}/{len(sel)} peticiones con timeout = {fallos/len(sel):.0%}")

print("\nResumen: durante el ataque los workers se saturan (libres a 0) y las "
      "peticiones legitimas dejan de atenderse. Cualquiera de las dos senales "
      "basta para levantar la bandera de slowloris.")
