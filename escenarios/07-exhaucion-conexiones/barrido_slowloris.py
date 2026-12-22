#!/usr/bin/env python3
"""Barrido de intensidad del Slowloris (escenario 07).

Por cada numero de conexiones que mantiene el atacante, dibuja el pico de
workers de Apache ocupados y el porcentaje de peticiones legitimas servidas.
Sale del barrido.csv.
"""
import csv, glob, os
import matplotlib.pyplot as plt

csv_path = sorted(glob.glob("data/escenarios/07-barrido-*/barrido.csv"))[-1]
conex, workers, exito = [], [], []
with open(csv_path) as f:
    for r in csv.DictReader(f):
        conex.append(int(r["conexiones"]))
        workers.append(int(r["workers_pico"]))
        exito.append(float(r["exito_pct"]))

x = [str(c) for c in conex]
os.makedirs("figuras_memoria", exist_ok=True)

fig, ax1 = plt.subplots(figsize=(9, 5))
ax1.plot(x, workers, "o-", color="tab:brown", label="pico de workers")
ax1.axhline(15, ls=":", color="tab:brown")
ax1.set_xlabel("Conexiones mantenidas por el atacante")
ax1.set_ylabel("Pico de workers ocupados", color="tab:brown")
ax1.set_ylim(0, 17)

ax2 = ax1.twinx()
ax2.plot(x, exito, "s-", color="tab:green")
ax2.set_ylabel("% de peticiones del cliente servidas", color="tab:green")
ax2.set_ylim(0, 105)

plt.title("Barrido de intensidad: cada conexion ocupa un worker, 15 lo llenan")
fig.tight_layout()
fig.savefig("figuras_memoria/barrido_slowloris.png", dpi=120)
print("Guardada en figuras_memoria/barrido_slowloris.png")
