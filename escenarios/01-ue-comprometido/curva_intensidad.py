#!/usr/bin/env python3
"""Curva de detectabilidad del terminal comprometido (escenario 01).

Para cada intensidad del barrido calcula cuantas veces sube el caudal de
subida del UE3 (el terminal comprometido) durante el ataque respecto al
trafico normal previo, y lo dibuja frente a la intensidad.
"""
import csv, glob, os
from collections import defaultdict
import matplotlib.pyplot as plt

UE = "2"                 # UE3: los ue_id del CSV van 0, 1, 2
METRICA = "DRB.UEThpUl"  # caudal de subida
T_NORMAL, T_INI, T_FIN = 55, 60, 120   # tramos: normal <55, ataque 60-120


def media(xs):
    return sum(xs) / len(xs) if xs else 0


def factor(csv_path):
    normal, ataque = [], []
    with open(csv_path) as f:
        for fila in csv.DictReader(f):
            if fila["ue_id"] != UE:
                continue
            t, v = float(fila["t_rel"]), float(fila[METRICA])
            if t < T_NORMAL:
                normal.append(v)
            elif T_INI <= t <= T_FIN:
                ataque.append(v)
    base = media(normal)
    return media(ataque) / base if base else 0


def a_bits(etq):
    return float(etq[:-1]) * (1_000_000 if etq[-1] in "Mm" else 1_000)


# Un punto por intensidad (promediando si hay repeticiones)
factores = defaultdict(list)
for ses in glob.glob("data/escenarios/01-ue-comprometido-*"):
    etq = os.path.basename(ses).split("-")[3]      # 80K, 500K, 1M...
    csv_path = os.path.join(ses, "metricas.csv")
    if etq[-1] not in "KkMm" or not os.path.isfile(csv_path):
        continue
    factores[etq].append(factor(csv_path))

puntos = sorted((a_bits(e), media(f), e) for e, f in factores.items())
etiquetas = [p[2] for p in puntos]
valores = [p[1] for p in puntos]

plt.figure(figsize=(8, 5))
plt.plot(etiquetas, valores, "o-")
plt.xlabel("Intensidad del ataque (caudal de subida del UE3)")
plt.ylabel("Factor de subida del caudal UL (ataque / normal)")
plt.title("Curva de detectabilidad del terminal comprometido")
plt.grid(True, alpha=0.3)
plt.tight_layout()
os.makedirs("figuras_memoria", exist_ok=True)
salida = "figuras_memoria/curva_01.png"
plt.savefig(salida, dpi=120)

for e, v in zip(etiquetas, valores):
    print(f"  {e:>5}  x{v:.1f}")
print(f"Guardada en {salida}")
