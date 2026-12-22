#!/usr/bin/env python3
"""Resultado de la xApp maliciosa (escenario 09), tres paneles en el tiempo.

La avalancha de 20 suscripciones carga la plataforma del RIC:
  1) CPU de e2term (%): de ~0 en reposo a 3-5 % durante el ataque
  2) memoria de submgr (MiB): sube y NO se libera (estado de las suscripciones)
  3) memoria de la xApp (MiB): sube durante el ataque, se libera al desuscribirse

Lee el ric_metricas.csv (formato largo: una fila por contenedor y epoch).
"""
import csv, os
from collections import defaultdict
import matplotlib.pyplot as plt

S = "data/escenarios/09-xapp-maliciosa-20subs-20261208-1120"


def mem(x):
    return float(x.replace("MiB", "").replace("GiB", "").strip())


datos = defaultdict(dict)   # epoch -> {cpu, sub, xapp}
for r in csv.DictReader(open(os.path.join(S, "ric_metricas.csv"))):
    try:
        ep = int(r["epoch"])
    except ValueError:
        continue
    c = r["contenedor"]
    if c == "ric_e2term":
        datos[ep]["cpu"] = float(r["cpu_pct"])
    elif c == "ric_submgr":
        datos[ep]["sub"] = mem(r["mem"])
    elif c == "python_xapp_runner":
        datos[ep]["xapp"] = mem(r["mem"])

eps = sorted(datos)
t0 = eps[0]
t = [e - t0 for e in eps]
cpu = [datos[e].get("cpu", 0) for e in eps]
sub = [datos[e].get("sub", 0) for e in eps]
xapp = [datos[e].get("xapp", 0) for e in eps]

# Ventana de ataque: donde la CPU de e2term se dispara por encima del 1 %
alto = [t[i] for i in range(len(t)) if cpu[i] > 1]
a0, a1 = (alto[0], alto[-1]) if alto else (None, None)

os.makedirs("figuras_memoria", exist_ok=True)
fig, (a, b, c) = plt.subplots(3, 1, figsize=(10, 9), sharex=True)
a.plot(t, cpu, "o-", color="tab:red", markersize=3)
a.set_ylabel("CPU e2term (%)")
b.plot(t, sub, "o-", color="tab:blue", markersize=3)
b.set_ylabel("Memoria submgr (MiB)")
c.plot(t, xapp, "o-", color="tab:green", markersize=3)
c.set_ylabel("Memoria xApp (MiB)")
c.set_xlabel("Tiempo de sesion (s)")

if a0 is not None:
    for ax in (a, b, c):
        ax.axvline(a0, ls="--", color="gray")
        ax.axvline(a1, ls="--", color="gray")

plt.suptitle("Escenario 09: la avalancha de suscripciones carga la plataforma del RIC")
fig.tight_layout()
fig.savefig("figuras_memoria/resultado_xapp.png", dpi=120)
print("Guardada en figuras_memoria/resultado_xapp.png")
print(f"  ataque entre t={a0}s y t={a1}s")
print(f"  submgr: {min(sub):.0f} -> {max(sub):.0f} MiB | xApp: {min(xapp):.0f} -> {max(xapp):.0f} MiB")
