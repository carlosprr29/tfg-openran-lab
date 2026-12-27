#!/usr/bin/env python3
# Detector de coherencia interna (version realista, SOLO con lo reportado).
# El caudal y el volumen transmitido tienen que ir juntos: su relacion ronda 1.
# Aprendemos esa banda normal y marcamos la fila cuando la relacion se rompe.
# No usa el valor real, asi que es comprobable en una red de verdad.
#
# Caza el ENVENENAMIENTO (el atacante amaña una metrica y no las demas -> se
# rompe la relacion) pero NO el ENMASCARAMIENTO (ahi falsifica todo de forma
# coherente, asi que por dentro sigue cuadrando). Eso es correcto y esperado:
# el enmascaramiento es un ataque "sigiloso" que una comprobacion de coherencia
# no puede ver (ver la memoria).
#
# Ejecutar:  python3 detector_coherencia_interna.py   (desde cualquier sitio)

import csv, glob, os, statistics as st

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")
UL = ("DRB.UEThpUl", "DRB.RlcSduTransmittedVolumeUL")
DL = ("DRB.UEThpDl", "DRB.RlcSduTransmittedVolumeDL")

def escenario(folder):
    if folder.startswith("01-"): return "01"
    if folder.startswith("04-"): return "04"
    if folder.startswith("05-envenenamiento"): return "05-env"
    if folder.startswith("05-enmascaramiento"): return "05-enm"
    if folder.startswith("06-"): return "06"
    if folder.startswith("07-"): return "07"
    if folder.startswith("08-"): return "08"
    return None

def ratio(r, par):
    try:
        caudal = float(r.get(par[0]) or 0)
        volumen = float(r.get(par[1]) or 0)
    except ValueError:
        return None
    if volumen <= 0:
        return None            # sin volumen no hay relacion que comprobar
    return caudal / volumen

sesiones = [p for p in sorted(glob.glob(os.path.join(ESCEN, "*", "metricas.csv")))
            if escenario(os.path.basename(os.path.dirname(p)))]

# --- Aprender la banda normal del ratio (fase normal, todos los escenarios) ---
norm_ul, norm_dl = [], []
for ruta in sesiones:
    for r in csv.DictReader(open(ruta)):
        try:
            if float(r["t_rel"]) >= 55:
                continue
        except (KeyError, ValueError):
            continue
        a, b = ratio(r, UL), ratio(r, DL)
        if a is not None: norm_ul.append(a)
        if b is not None: norm_dl.append(b)

def banda(x):
    m, s = st.mean(x), st.pstdev(x)
    return (m - 3 * s, m + 3 * s)

banda_ul, banda_dl = banda(norm_ul), banda(norm_dl)

def incoherente(r):
    a, b = ratio(r, UL), ratio(r, DL)
    if a is not None and not (banda_ul[0] <= a <= banda_ul[1]): return True
    if b is not None and not (banda_dl[0] <= b <= banda_dl[1]): return True
    return False

# --- Medir -------------------------------------------------------------------
print(f"Banda normal del ratio caudal/volumen  UL: {banda_ul[0]:.2f}..{banda_ul[1]:.2f}"
      f"   DL: {banda_dl[0]:.2f}..{banda_dl[1]:.2f}\n")

for esc, nombre in [("05-env", "envenenamiento"), ("05-enm", "enmascaramiento")]:
    det = tot = 0
    for ruta in sesiones:
        if escenario(os.path.basename(os.path.dirname(ruta))) != esc:
            continue
        for r in csv.DictReader(open(ruta)):
            try:
                t = float(r["t_rel"])
            except (KeyError, ValueError):
                continue
            if 60 <= t <= 120 and r.get("ue_id") == "2":
                tot += 1; det += incoherente(r)
    if tot:
        print(f"  {nombre:16} deteccion UE3 en ataque: {det}/{tot} = {det/tot:.0%}")

falsas = normales = 0
for ruta in sesiones:
    for r in csv.DictReader(open(ruta)):
        try:
            if float(r["t_rel"]) >= 55:
                continue
        except (KeyError, ValueError):
            continue
        normales += 1; falsas += incoherente(r)
print(f"\n  Falsas alarmas (normal, todos los escenarios): {falsas}/{normales} = {falsas/normales:.1%}")
