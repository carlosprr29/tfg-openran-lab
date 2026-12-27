#!/usr/bin/env python3
# Detector de tormenta de senalizacion (escenario 06).
# La senal es el RITMO de registros en el AMF a lo largo del tiempo. En calma el
# ritmo es ~0; durante la tormenta se dispara. El detector aprende el ritmo normal
# de cada sesion y marca los intervalos que lo superan con margen (umbral
# adaptativo, no un numero fijo: asi vale para distintas cargas, que es la
# lección de la literatura sobre tormentas de senalizacion).
#
# Lee registros_serie.log: una linea "t_rel registros_acumulados cpu" cada ~5 s,
# y una primera linea "# ataque <inicio> <fin>" con la ventana en segundos.
# El ritmo por intervalo = diferencia de los registros acumulados, en reg/min.
#
# Nota honesta (para la memoria): en el laboratorio el ritmo normal es casi 0
# (nadie se reregistra en los tramos de calma), asi que la tormenta destaca de
# forma tajante. En una red real habria un goteo de registros de fondo y el
# umbral adaptativo se calibraria contra ese fondo.
#
# Ejecutar:  python3 detector_06.py   (desde cualquier sitio)

import glob, os
import numpy as np

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")

def leer(ruta):
    ini = fin = None
    t, cum = [], []
    for linea in open(ruta):
        linea = linea.strip()
        if not linea:
            continue
        if linea.startswith("#"):
            p = linea.split()
            if len(p) >= 4 and p[1] == "ataque":
                ini, fin = float(p[2]), float(p[3])
            continue
        p = linea.split()
        t.append(float(p[0])); cum.append(float(p[1]))
    # ritmo por intervalo, en registros por minuto
    ritmo = []
    for i in range(1, len(t)):
        dt = t[i] - t[i-1]
        rpm = (cum[i] - cum[i-1]) / dt * 60 if dt > 0 else 0
        ritmo.append((t[i], rpm))
    return ini, fin, ritmo

sesiones = sorted(glob.glob(os.path.join(ESCEN, "06-senalizacion-ueransim-*", "registros_serie.log")))

for ruta in sesiones:
    ses = os.path.basename(os.path.dirname(ruta))
    ini, fin, ritmo = leer(ruta)
    if ini is None:
        print(f"{ses}: sin marca de ventana de ataque, salto"); continue

    normal = [r for tr, r in ritmo if tr < ini or tr > fin]
    ataque = [r for tr, r in ritmo if ini <= tr <= fin]

    # umbral adaptativo: media del ritmo normal + 3 desviaciones, con un suelo
    # pequeno para no saltar por un registro suelto legitimo
    base = np.mean(normal) if normal else 0
    disp = np.std(normal) if normal else 0
    umbral = max(base + 3 * disp, 30)   # reg/min

    det = sum(1 for r in ataque if r > umbral) / len(ataque) if ataque else 0
    fa = sum(1 for r in normal if r > umbral)

    print(f"=== {ses} ===")
    print(f"  ritmo normal: {base:.0f} reg/min (pico {max(normal) if normal else 0:.0f})")
    print(f"  ritmo ataque: pico {max(ataque) if ataque else 0:.0f} reg/min")
    print(f"  umbral (adaptativo): {umbral:.0f} reg/min")
    print(f"  deteccion (intervalos de ataque marcados): {det:.0%}")
    print(f"  falsas alarmas en normal: {fa}/{len(normal)}")
