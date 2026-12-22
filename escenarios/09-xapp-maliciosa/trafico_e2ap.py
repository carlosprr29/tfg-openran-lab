#!/usr/bin/env python3
"""Trafico E2AP del escenario 09 (xApp maliciosa).

Cuenta, por segundo, los mensajes E2AP de cada tipo en el pcap:
  - RICindication (procedureCode 5): los informes KPM, la avalancha
  - RICsubscription (8) y RICsubscriptionDelete (9): las altas y las bajas

Usa tshark para leer el pcap. Un mismo paquete SCTP puede llevar varios mensajes
E2AP (el campo sale como "5,5,5"), por eso se parte por comas y se cuenta cada uno.
"""
import glob, os, subprocess
from collections import defaultdict
import matplotlib.pyplot as plt

pcaps = sorted(glob.glob("data/escenarios/09-xapp-maliciosa/captura/*.pcap"))
PCAP = pcaps[0]

salida = subprocess.run(
    ["tshark", "-r", PCAP, "-Y", "e2ap", "-T", "fields",
     "-e", "frame.time_relative", "-e", "e2ap.procedureCode"],
    capture_output=True, text=True).stdout


def contar(texto):
    ind, alta, baja = defaultdict(int), defaultdict(int), defaultdict(int)
    for linea in texto.splitlines():
        p = linea.split("\t")
        if len(p) < 2 or not p[1]:
            continue
        seg = int(float(p[0]))
        for cod in p[1].split(","):
            if cod == "5":
                ind[seg] += 1
            elif cod == "8":
                alta[seg] += 1
            elif cod == "9":
                baja[seg] += 1
    return ind, alta, baja


ind, alta, baja = contar(salida)
tmax = max([0] + list(ind) + list(alta) + list(baja))
t = list(range(tmax + 1))
y_ind = [ind.get(s, 0) for s in t]
y_sub = [alta.get(s, 0) + baja.get(s, 0) for s in t]

os.makedirs("figuras_memoria", exist_ok=True)
plt.figure(figsize=(10, 5))
plt.plot(t, y_ind, color="tab:red", label="RICindication (informes KPM)")
plt.bar(t, y_sub, color="tab:blue", label="RICsubscription (altas/bajas)")
plt.xlabel("Tiempo de captura (s)")
plt.ylabel("Mensajes E2AP por segundo")
plt.title("Escenario 09: trafico E2AP en el enlace DU-RIC")
plt.legend()
plt.tight_layout()
plt.savefig("figuras_memoria/resultado_e2ap_trafico.png", dpi=120)
print("Guardada en figuras_memoria/resultado_e2ap_trafico.png")
print(f"  pico RICindication: {max(y_ind)}/s | altas: {sum(alta.values())} | bajas: {sum(baja.values())}")
