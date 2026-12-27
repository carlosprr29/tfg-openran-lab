#!/usr/bin/env python3
# Detector baseline con Isolation Forest.
# Entrena solo con trafico normal y marca como sospechoso lo que se sale,
# mirando los KPM de un instante (foto a foto).
# Ejecutar:  python3 detector_baseline.py   (desde cualquier sitio)

import csv, glob, os
import numpy as np
import pandas as pd
from sklearn.ensemble import IsolationForest
from sklearn.preprocessing import StandardScaler

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")
FEAT = ["DRB.UEThpDl", "DRB.UEThpUl",
        "DRB.RlcSduTransmittedVolumeDL", "DRB.RlcSduTransmittedVolumeUL"]

# --- 1. Juntar los metricas.csv y etiquetar ----------------------------------

def escenario(folder):
    if folder.startswith("01-"): return "01"
    if folder.startswith("04-"): return "04"
    if folder.startswith("05-envenenamiento"): return "05-env"
    if folder.startswith("05-enmascaramiento"): return "05-enm"
    if folder.startswith("06-"): return "06"
    if folder.startswith("07-"): return "07"
    if folder.startswith("08-"): return "08"
    return None                    # el 02 lo dejamos fuera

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
        fila = {"sesion": folder, "escenario": esc,
                "ue_id": str(r.get("ue_id", "")), "t_rel": t, "fase": fase(t)}
        for c in FEAT:
            v = r.get(c, "")
            fila[c] = float(v) if v not in ("", None) else np.nan
        filas.append(fila)

df = pd.DataFrame(filas)
df = df[df["fase"].isin(["normal", "ataque"])]
df.to_csv(os.path.join(AQUI, "dataset_metricas.csv"), index=False)
print(f"Dataset: {len(df)} fotos de {df['sesion'].nunique()} sesiones\n")

# --- 2 y 3. Separar normales (70/30) y escalar -------------------------------

normal = df[df["fase"] == "normal"]
orden = np.random.RandomState(42).permutation(len(normal))
corte = int(0.7 * len(normal))
train = normal.iloc[orden[:corte]]
normal_reservado = normal.iloc[orden[corte:]]

escala = StandardScaler().fit(train[FEAT])

# --- 4 y 5. Entrenar y poner el liston en el 5% ------------------------------

modelo = IsolationForest(n_estimators=200, random_state=42)
modelo.fit(escala.transform(train[FEAT]))
listón = np.percentile(modelo.score_samples(escala.transform(train[FEAT])), 5)

def marca(sub):
    return modelo.score_samples(escala.transform(sub[FEAT])) < listón

# --- 6. Medir ----------------------------------------------------------------

print("Deteccion del UE3 durante el ataque:")
for e in ["01", "04", "05-env", "05-enm", "07", "08"]:
    sub = df[(df["escenario"] == e) & (df["ue_id"] == "2") & (df["fase"] == "ataque")]
    if len(sub) == 0:
        continue
    print(f"  {e:8} {len(sub):3} fotos  ->  {marca(sub).mean():.0%}")

print(f"\nFalsas alarmas en normal: {marca(normal_reservado).mean():.1%}  (objetivo ~5%)")
