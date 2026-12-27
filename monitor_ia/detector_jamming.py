#!/usr/bin/env python3
# Detector de jamming (escenario 04), con dos senales complementarias. La clave
# es que cada sesion se compara contra SU PROPIA linea base normal, no contra una
# comun: asi una toma con baseline alto o ruidoso no estropea a las demas (y es la
# forma fisica de medir el jamming: cuanto se degrada el enlace respecto a antes).
#
#   A. Retardo alto: el jamming dispara el retardo RLC de bajada del terminal.
#      Marcamos la muestra si supera 2x la mediana del retardo normal DE ESA
#      SESION. Pilla el jamming flojo y medio.
#   B. Terminal mudo: con jamming fuerte el enlace de UE3 se cae tanto que deja de
#      reportar; da muchas menos muestras en el ataque que en su propia fase
#      normal. Pilla el jamming fuerte, donde apenas hay retardo que medir.
# Se levanta la bandera si cualquiera de las dos dispara.
#
# Nota honesta (para la memoria): probamos la SINR (sinr.log), pero su valor es
# demasiado ruidoso en esta radio emulada para servir de senal. Lo util del
# relanzamiento fue que el retardo quedo limpio. La SINR si corrobora la senal B:
# UE3 tambien enmudece en el sinr.log durante el jamming fuerte.
#
# Ejecutar:  python3 detector_jamming.py   (desde cualquier sitio)

import csv, glob, os, re
import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")
RETARDO = "DRB.RlcSduDelayDl"
FACTOR = 2.0          # cuanto debe subir el retardo sobre su normal para marcar

def fase(t):
    if t < 55: return "normal"
    if 60 <= t <= 120: return "ataque"
    return "otro"

def medir(ruta):
    # retardo de UE3 por fase y numero de muestras de UE3 por fase
    ret = {"normal": [], "ataque": []}
    cnt = {"normal": 0, "ataque": 0}
    for r in csv.DictReader(open(ruta)):
        if r.get("ue_id") != "2":        # UE3 = ue_id 2
            continue
        try:
            t = float(r["t_rel"])
        except (KeyError, ValueError):
            continue
        f = fase(t)
        if f == "otro":
            continue
        cnt[f] += 1
        try:
            v = float(r.get(RETARDO) or "nan")
            if v == v:
                ret[f].append(v)
        except (TypeError, ValueError):
            pass
    return ret, cnt

sesiones = sorted(glob.glob(os.path.join(ESCEN, "04-jamming-dl-*", "metricas.csv")))

print(f"{'sesion':40} {'retardo':>8} {'mudo':>6}  veredicto")
falsas = total_normal = 0
for ruta in sesiones:
    ret, cnt = medir(ruta)
    if not ret["normal"]:
        continue
    umbral = FACTOR * np.median(ret["normal"])

    # senal A: fraccion de muestras de ataque con el retardo disparado
    detA = (sum(1 for v in ret["ataque"] if v > umbral) / len(ret["ataque"])) if ret["ataque"] else 0.0
    # senal B: UE3 reporta mucho menos que en su propia fase normal
    mudo = max(0.0, 1 - cnt["ataque"] / cnt["normal"]) if cnt["normal"] else 0.0

    jamming = detA >= 0.5 or mudo >= 0.5
    ses = os.path.basename(os.path.dirname(ruta))
    print(f"{ses:40} {detA:>7.0%} {mudo:>5.0%}  {'JAMMING' if jamming else '-'}")

    # falsas alarmas: muestras normales que superarian su propio umbral
    falsas += sum(1 for v in ret["normal"] if v > umbral)
    total_normal += len(ret["normal"])

print(f"\nFalsas alarmas en normal: {falsas}/{total_normal} = {falsas/total_normal:.0%}")
