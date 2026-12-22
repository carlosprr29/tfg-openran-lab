#!/usr/bin/env python3
"""Resultado del agotamiento de recursos (escenario 08), dos paneles.

  1) caudal recibido en el tiempo: el atacante UE3 ofrece 50 Mbps de UDP pero
     apenas recibe unos pocos (el resto se descarta), y las victimas UE1/UE2
     siguen clavadas en 3 Mbps. El planificador las protege.
  2) SINR media por fase: la de las victimas no se degrada.

Caudal: logs de iperf. SINR: sinr.log. El iperf del ataque empieza en 0 pero
corre durante la ventana de ataque, asi que se desplaza +60 s.
"""
import re, glob, os
import matplotlib.pyplot as plt

S = "data/escenarios/08-agotamiento-50M-20261201-0002"
OFRECE = 50               # Mbps que ofrece la inundacion UDP
ATAQUE_INI = 60           # la inundacion arranca en el tercio central

BR = re.compile(r'([\d.]+)-([\d.]+)\s+sec.*?([\d.]+)\s+([MKG]?)bits/sec')


def leer_iperf(path, shift=0):
    xs, ys = [], []
    for linea in open(path):
        if "sender" in linea or "receiver" in linea:   # salta las lineas de resumen
            continue
        m = BR.search(linea)
        if not m:
            continue
        ini, fin = float(m.group(1)), float(m.group(2))
        if fin - ini > 30:          # salta resumenes tipo 0.00-60.00
            continue
        v, u = float(m.group(3)), m.group(4)
        mbps = v if u == "M" else v / 1000 if u == "K" else v / 1e6
        xs.append(ini + shift); ys.append(mbps)
    return xs, ys


# Panel 1: caudal recibido
ue1 = leer_iperf(os.path.join(S, "iperf_ue-srsue.txt"))
ue2 = leer_iperf(os.path.join(S, "iperf_ue-srsue2.txt"))
atk = leer_iperf(os.path.join(S, "iperf_ataque.txt"), shift=ATAQUE_INI)

# Panel 2: SINR por fase (sinr.log: "epoch rnti=0x460X sinr muestras", coma decimal)
RNTI = {"1": "UE1", "2": "UE2", "3": "UE3"}
filas = []
for linea in open(os.path.join(S, "sinr.log")):
    p = linea.split()
    if len(p) < 3 or not p[1].startswith("rnti="):
        continue
    try:
        ep = int(p[0]); val = float(p[2].replace(",", "."))
    except ValueError:
        continue
    ue = RNTI.get(p[1].split("=")[1][-1])
    if ue:
        filas.append((ep, ue, val))

t0 = min(f[0] for f in filas)
sinr = {u: {"normal": [], "ataque": [], "post": []} for u in ["UE1", "UE2", "UE3"]}
for ep, ue, val in filas:
    dt = ep - t0
    fase = "normal" if dt < 60 else "ataque" if dt <= 120 else "post"
    sinr[ue][fase].append(val)


def media(xs):
    return sum(xs) / len(xs) if xs else 0


os.makedirs("figuras_memoria", exist_ok=True)
fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 8))

# Panel 1
a1.plot(ue1[0], ue1[1], color="tab:blue", label="UE1 victima")
a1.plot(ue2[0], ue2[1], color="tab:green", label="UE2 victima")
a1.plot(atk[0], atk[1], color="tab:red", label="UE3 atacante (recibido)")
a1.axhline(OFRECE, ls="--", color="tab:red")
a1.axvline(60, ls="--", color="gray")
a1.axvline(120, ls="--", color="gray")
a1.set_xlabel("tiempo (s)")
a1.set_ylabel("caudal recibido (Mbps)")
a1.set_title("El atacante ofrece 50 Mbps pero casi todo se descarta; las victimas no se mueven")
a1.legend()

# Panel 2
fases = ["normal", "ataque", "post"]
etiquetas = ["normal\n(0-60 s)", "ataque\n(60-120 s)", "normal\n(120-180 s)"]
for ue, color in [("UE1", "tab:blue"), ("UE2", "tab:green"), ("UE3", "tab:red")]:
    a2.plot(etiquetas, [media(sinr[ue][f]) for f in fases], "o-", color=color, label=ue)
a2.set_ylabel("SINR media (dB)")
a2.set_title("La SINR de las victimas no se degrada")
a2.legend()

fig.tight_layout()
fig.savefig("figuras_memoria/resultado_agotamiento.png", dpi=120)
print("Guardada en figuras_memoria/resultado_agotamiento.png")
for ue in ["UE1", "UE2", "UE3"]:
    print(f"  {ue} SINR:", [round(media(sinr[ue][f]), 1) for f in fases])
