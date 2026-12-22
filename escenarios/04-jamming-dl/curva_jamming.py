#!/usr/bin/env python3
"""Figuras del jamming en bajada (escenario 04).

Para cada intensidad de jamming hay varios lanzamientos; se usa el que tiene el
retardo normal del UE3 mas limpio. Con esa sesion mide, en los tres terminales,
el caudal y el retardo de bajada durante el ataque frente al normal.
  - figuras_memoria/curva_jamming.png    caudal y retardo (ataque/normal) por UE
  - figuras_memoria/frontera_jamming.png retardo absoluto del UE3 vs su normal
"""
import csv, glob, os, statistics
from collections import defaultdict
import matplotlib.pyplot as plt

THP = "DRB.UEThpDl"        # caudal de bajada
RET = "DRB.RlcSduDelayDl"  # retardo de bajada
T_NORMAL, T_INI, T_FIN = 55, 60, 120
UES = ["0", "1", "2"]
ETIQUETA = {"0": "UE1 (g=1.0)", "1": "UE2 (g=0.316)", "2": "UE3 (g=0.1)"}
COLOR = {"0": "tab:blue", "1": "tab:orange", "2": "tab:red"}
VIVO = 0.15               # el UE3 aguanta la sesion si conserva >15% del caudal


def media(xs):
    return sum(xs) / len(xs) if xs else 0


def med(xs):
    return statistics.median(xs) if xs else 0


def medir(csv_path):
    d = {u: {"thp_n": [], "thp_a": [], "ret_n": [], "ret_a": []} for u in UES}
    with open(csv_path) as f:
        for fila in csv.DictReader(f):
            u = fila.get("ue_id")
            if u not in d:
                continue
            try:
                t = float(fila["t_rel"]); thp = float(fila[THP]); ret = float(fila[RET])
            except (ValueError, KeyError):
                continue
            if t < T_NORMAL:
                d[u]["thp_n"].append(thp); d[u]["ret_n"].append(ret)
            elif T_INI <= t <= T_FIN:
                d[u]["thp_a"].append(thp); d[u]["ret_a"].append(ret)
    return d


# Agrupar sesiones por nivel y quedarse con el baseline del UE3 mas limpio
por_nivel = defaultdict(list)
for ses in glob.glob("data/escenarios/04-jamming-dl-*"):
    partes = os.path.basename(ses).split("-")
    try:
        nivel = float(partes[3])
    except (IndexError, ValueError):
        continue
    csv_path = os.path.join(ses, "metricas.csv")
    if os.path.isfile(csv_path):
        por_nivel[nivel].append(medir(csv_path))

elegidas = {n: min(c, key=lambda m: med(m["2"]["ret_n"]) or float("inf"))
            for n, c in por_nivel.items()}

xs = sorted(elegidas)
etq = [str(x) for x in xs]
thp_ratio = {u: [] for u in UES}
ret_ratio = {u: [] for u in UES}
ue3_ret_ataque, ue3_norm = [], []
for x in xs:
    m = elegidas[x]
    ue3_norm += m["2"]["ret_n"]
    for u in UES:
        thp_n, thp_a = media(m[u]["thp_n"]), media(m[u]["thp_a"])
        ret_n, ret_a = med(m[u]["ret_n"]), med(m[u]["ret_a"])
        thp_ratio[u].append(thp_a / thp_n if thp_n else 0)
        ret_ratio[u].append(ret_a / ret_n if ret_n else 0)
        if u == "2":
            ue3_ret_ataque.append(ret_a)

# Nivel donde el UE3 colapsa: a partir de ahi su retardo no tiene sentido
corte = next((i for i, r in enumerate(thp_ratio["2"]) if r < VIVO), len(xs))

os.makedirs("figuras_memoria", exist_ok=True)

# Figura 1: caudal (todos los niveles) y retardo (UE3 hasta el colapso)
fig, (a1, a2) = plt.subplots(2, 1, figsize=(9, 8), sharex=True)
for u in UES:
    a1.plot(etq, thp_ratio[u], "o-", color=COLOR[u], label=ETIQUETA[u])
    n = corte if u == "2" else len(xs)
    a2.plot(etq[:n], ret_ratio[u][:n], "o-", color=COLOR[u], label=ETIQUETA[u])
a1.axhline(1, ls=":", color="gray")
a2.axhline(1, ls=":", color="gray")
a1.set_ylabel("Caudal de bajada (ataque/normal)")
a2.set_ylabel("Retardo de bajada (ataque/normal)")
a2.set_xlabel("Intensidad del jamming")
a1.legend(); a2.legend()
fig.tight_layout()
fig.savefig("figuras_memoria/curva_jamming.png", dpi=120)

# Figura 2: retardo absoluto del UE3 (hasta el colapso) frente a su normal
base, sigma = med(ue3_norm), statistics.pstdev(ue3_norm) if len(ue3_norm) > 1 else 0
fig2, ax = plt.subplots(figsize=(9, 5))
ax.plot(etq[:corte], ue3_ret_ataque[:corte], "o-", color="tab:red", label="retardo UE3 en ataque")
ax.axhline(base, ls="--", color="tab:green", label="retardo normal del UE3")
if sigma:
    ax.axhspan(base - 2 * sigma, base + 2 * sigma, color="tab:green", alpha=0.12)
ax.set_xlabel("Intensidad del jamming")
ax.set_ylabel("Retardo de bajada del UE3")
ax.legend()
fig2.tight_layout()
fig2.savefig("figuras_memoria/frontera_jamming.png", dpi=120)

print("Guardadas en figuras_memoria/")
