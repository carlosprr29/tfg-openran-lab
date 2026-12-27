#!/usr/bin/env python3
# Detector temporal: mismo Isolation Forest, pero mirando ventanas de varias
# fotos seguidas en vez de fotos sueltas. A cada ventana le sacamos la media
# (el nivel sostenido) y la desviacion (cuanto fluctua) de cada KPM.
# Ejecutar:  python3 detector_temporal.py   (desde cualquier sitio)

import csv, glob, os
import numpy as np
import pandas as pd
from sklearn.ensemble import IsolationForest
from sklearn.preprocessing import StandardScaler

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")
KPM = ["DRB.UEThpDl", "DRB.UEThpUl",
       "DRB.RlcSduTransmittedVolumeDL", "DRB.RlcSduTransmittedVolumeUL"]
W = 5                      # fotos por ventana (~12 s con el muestreo del lab)

# --- 1. Leer los metricas.csv y etiquetar por fase ---------------------------

def escenario(folder):
    if folder.startswith("01-"): return "01"
    if folder.startswith("04-"): return "04"
    if folder.startswith("05-envenenamiento"): return "05-env"
    if folder.startswith("05-enmascaramiento"): return "05-enm"
    if folder.startswith("06-"): return "06"
    if folder.startswith("07-"): return "07"
    if folder.startswith("08-"): return "08"
    return None

def fase(t):
    if t < 55: return "normal"
    if 60 <= t <= 120: return "ataque"
    return "transicion"

filas = []
for ruta in sorted(glob.glob(os.path.join(ESCEN, "*", "metricas.csv"))):
    folder = os.path.basename(os.path.dirname(ruta))
    esc = escenario(folder)
    if esc is None:
        continue
    for r in csv.DictReader(open(ruta)):
        try:
            t = float(r["t_rel"])
        except (KeyError, ValueError):
            continue
        d = {"sesion": folder, "escenario": esc,
             "ue_id": str(r.get("ue_id", "")), "t_rel": t, "fase": fase(t)}
        for c in KPM:
            v = r.get(c, "")
            d[c] = float(v) if v not in ("", None) else np.nan
        filas.append(d)

df = pd.DataFrame(filas)
df = df[df["fase"].isin(["normal", "ataque"])]

# --- 2. Formar ventanas ------------------------------------------------------
# Juntamos fotos seguidas del MISMO UE, MISMA sesion y MISMA fase, para no
# mezclar normal con ataque dentro de una ventana. De cada ventana sacamos
# media y desviacion de los cuatro KPM.

def resumen_ventanas(sub):
    sub = sub.sort_values("t_rel")
    salida = []
    for i in range(len(sub) - W + 1):
        tramo = sub.iloc[i:i + W]
        v = {"escenario": tramo["escenario"].iloc[0],
             "ue_id": tramo["ue_id"].iloc[0],
             "fase": tramo["fase"].iloc[0]}
        for c in KPM:
            v[c + "_media"] = tramo[c].mean()
            v[c + "_desv"] = tramo[c].std()
        salida.append(v)
    return salida

ventanas = []
for _, g in df.groupby(["sesion", "ue_id", "fase"]):
    if len(g) >= W:
        ventanas += resumen_ventanas(g)

V = pd.DataFrame(ventanas)
FEAT = [c + s for c in KPM for s in ("_media", "_desv")]

# --- 3. Entrenar solo con ventanas normales y poner el liston al 5% ----------

normal = V[V["fase"] == "normal"]
orden = np.random.RandomState(42).permutation(len(normal))
corte = int(0.7 * len(normal))
train = normal.iloc[orden[:corte]]
normal_reservado = normal.iloc[orden[corte:]]

escala = StandardScaler().fit(train[FEAT])
modelo = IsolationForest(n_estimators=200, random_state=42)
modelo.fit(escala.transform(train[FEAT]))
listón = np.percentile(modelo.score_samples(escala.transform(train[FEAT])), 5)

def marca(sub):
    return modelo.score_samples(escala.transform(sub[FEAT])) < listón

# --- 4. Medir ----------------------------------------------------------------

print(f"Ventanas de {W} fotos. Total: {len(V)}  (normales {len(normal)})\n")
print("Deteccion del UE3 durante el ataque:")
for e in ["01", "04", "05-env", "05-enm", "07", "08"]:
    sub = V[(V["escenario"] == e) & (V["ue_id"] == "2") & (V["fase"] == "ataque")]
    if len(sub) == 0:
        continue
    print(f"  {e:8} {len(sub):3} ventanas  ->  {marca(sub).mean():.0%}")

print(f"\nFalsas alarmas en normal: {marca(normal_reservado).mean():.1%}  (objetivo ~5%)")
