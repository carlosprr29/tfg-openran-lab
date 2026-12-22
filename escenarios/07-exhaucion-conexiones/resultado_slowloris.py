#!/usr/bin/env python3
"""Resultado del Slowloris (escenario 07), tres paneles en el tiempo.

  1) tiempo de respuesta del cliente (verde servido, rojo sin servicio)
  2) workers de Apache ocupados (se topan en 15)
  3) caudal de bajada de los tres UE (el atacante casi no mueve datos)

El servicio cae, pero el caudal del RAN no se inmuta.
"""
import csv, glob, os
from collections import defaultdict
import matplotlib.pyplot as plt

S = sorted(s for s in glob.glob("data/escenarios/07-exhaucion-*")
           if os.path.isfile(os.path.join(s, "apache_workers.log")))[-1]
UE = {"0": ("UE1", "tab:blue"), "1": ("UE2", "tab:cyan"), "2": ("UE3 atacante", "tab:red")}

# Workers de Apache: "epoch ocupados idle"
wt, wv = [], []
for linea in open(os.path.join(S, "apache_workers.log")):
    p = linea.split()
    if len(p) >= 2:
        wt.append(int(p[0])); wv.append(int(p[1]))

# Latencia del cliente: "epoch estado segundos"
lt, lv, lok = [], [], []
for linea in open(os.path.join(S, "latencia_legitimo.log")):
    p = linea.split()
    if len(p) >= 3:
        lt.append(int(p[0])); lok.append(p[1] == "200"); lv.append(float(p[2]))

# Caudal DL por UE (metricas usa t_rel, segundos desde el inicio)
caudal = defaultdict(lambda: ([], []))
for r in csv.DictReader(open(os.path.join(S, "metricas.csv"))):
    try:
        t = float(r["t_rel"]); u = r["ue_id"]; dl = float(r["DRB.UEThpDl"])
    except (ValueError, KeyError):
        continue
    if u in UE:
        caudal[u][0].append(t); caudal[u][1].append(dl)

t0 = min(wt[0], lt[0])      # instante 0 de los logs; metricas ya va en t_rel

os.makedirs("figuras_memoria", exist_ok=True)
fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(10, 9), sharex=True)

# Panel 1: tiempo de respuesta, verde servido / rojo sin servicio
lx = [t - t0 for t in lt]
a1.plot([x for x, ok in zip(lx, lok) if ok], [v for v, ok in zip(lv, lok) if ok],
        "o", color="green", label="servida")
a1.plot([x for x, ok in zip(lx, lok) if not ok], [v for v, ok in zip(lv, lok) if not ok],
        "o", color="red", label="sin servicio")
a1.set_ylabel("tiempo de respuesta (s)")
a1.legend()

# Panel 2: workers ocupados (en escalon, salta en vertical)
a2.plot([t - t0 for t in wt], wv, drawstyle="steps-post", color="brown")
a2.axhline(15, ls=":", color="brown")
a2.set_ylabel("workers ocupados")

# Panel 3: caudal DL por UE
for u, (nombre, color) in UE.items():
    if caudal[u][0]:
        a3.plot(caudal[u][0], caudal[u][1], color=color, label=nombre)
a3.set_ylabel("caudal DL (kbps)")
a3.set_xlabel("tiempo (s)")
a3.legend()

# Marca del ataque (tercio central) con dos lineas verticales
for a in (a1, a2, a3):
    a.axvline(60, ls="--", color="gray")
    a.axvline(120, ls="--", color="gray")

plt.suptitle("Escenario 07: el servicio cae, el caudal del RAN no se inmuta")
fig.tight_layout()
fig.savefig("figuras_memoria/resultado_slowloris.png", dpi=120)
print("Guardada en figuras_memoria/resultado_slowloris.png")
