#!/usr/bin/env python3
"""Enmascaramiento (escenario 05, modo hold): caudal real vs reportado del UE3.

La xApp maliciosa reporta un caudal normal mientras el UE3 real se dispara.
Compara, en las tres fases (normal/ataque/normal), el caudal de subida real
(DRB.UEThpUl_real) con el reportado al detector (DRB.UEThpUl).
"""
import csv, glob, os
import matplotlib.pyplot as plt

UE = "2"
REP = "DRB.UEThpUl"        # lo que la xApp reporta al detector
REAL = "DRB.UEThpUl_real"  # lo que de verdad ocurre
FASES = [("normal (0-60 s)", 0, 60),
         ("ataque (60-120 s)", 60, 120),
         ("normal (120-180 s)", 120, 1e9)]


def media(xs):
    return sum(xs) / len(xs) if xs else 0


ses = sorted(s for s in glob.glob("data/escenarios/05-enmascaramiento-*")
             if os.path.isfile(os.path.join(s, "metricas.csv")))[-1]
real = {f[0]: [] for f in FASES}
rep = {f[0]: [] for f in FASES}
with open(os.path.join(ses, "metricas.csv")) as f:
    for fila in csv.DictReader(f):
        if fila.get("ue_id") != UE:
            continue
        try:
            t = float(fila["t_rel"]); vr = float(fila[REAL]); vp = float(fila[REP])
        except (ValueError, KeyError):
            continue
        for nombre, ini, fin in FASES:
            if ini <= t < fin:
                real[nombre].append(vr); rep[nombre].append(vp)
                break

x = [f[0] for f in FASES]
yr = [media(real[k]) for k in x]
yp = [media(rep[k]) for k in x]
for k, a, b in zip(x, yr, yp):
    print(f"{k:20} real={a:9.0f}  reportado={b:9.0f}")

os.makedirs("figuras_memoria", exist_ok=True)
plt.figure(figsize=(9, 5))
plt.plot(x, yr, "o-", color="tab:red", label="Caudal real del UE3")
plt.plot(x, yp, "o-", color="tab:blue", label="Caudal reportado al detector")
plt.ylabel("Caudal de subida del UE3 (DRB.UEThpUl)")
plt.title("Enmascaramiento: el ataque real que el detector no ve")
plt.legend(); plt.grid(True, alpha=0.3)
plt.tight_layout()
plt.savefig("figuras_memoria/curva_enmascaramiento.png", dpi=120)
print("Guardada en figuras_memoria/curva_enmascaramiento.png")
