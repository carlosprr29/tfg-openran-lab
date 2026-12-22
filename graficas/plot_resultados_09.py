#!/usr/bin/env python3
# Figura de resultado del escenario 09 (xApp maliciosa).
# Datos reales de ric_metricas.csv de la ejecucion 20261208-1120.
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter

# epoch, e2term_cpu, submgr_mem, pxr_cpu, pxr_mem
datos = [
 (1796725217,0.04,17.60,103.79,71.74),
 (1796725221,0.03,17.99,0.13,72.95),
 (1796725225,0.09,17.99,102.98,73.22),
 (1796725230,0.08,18.24,106.57,73.48),
 (1796725234,0.03,18.93,102.50,73.25),
 (1796725238,0.08,18.93,102.80,73.25),
 (1796725242,0.06,18.68,111.24,73.50),
 (1796725246,0.06,18.68,103.85,73.25),
 (1796725250,0.03,18.90,110.56,73.32),
 (1796725254,0.07,18.90,104.84,73.32),
 (1796725258,0.07,18.90,112.04,73.32),
 (1796725263,0.07,18.90,103.55,73.57),
 (1796725267,0.03,18.90,106.79,73.57),
 (1796725271,0.03,18.90,104.32,73.34),
 (1796725275,0.14,18.90,103.66,73.34),
 (1796725279,0.03,18.90,103.24,73.59),
 (1796725283,0.10,18.90,201.50,120.70),
 (1796725287,4.37,23.23,113.51,124.20),
 (1796725291,4.83,23.23,112.74,126.80),
 (1796725295,3.37,23.36,110.44,129.60),
 (1796725300,4.22,23.36,112.87,133.00),
 (1796725304,3.81,23.36,113.38,135.80),
 (1796725308,5.05,23.36,113.66,138.90),
 (1796725312,4.56,23.36,111.79,142.00),
 (1796725316,3.54,23.36,111.82,144.90),
 (1796725320,4.08,23.36,113.17,147.30),
 (1796725324,3.58,23.36,114.23,148.30),
 (1796725328,2.89,23.36,121.79,142.20),
 (1796725333,2.60,23.36,119.90,142.80),
 (1796725337,3.54,23.36,110.39,143.60),
 (1796725341,5.04,23.36,111.30,144.40),
 (1796725345,5.26,23.36,121.04,145.30),
 (1796725349,4.54,23.61,109.13,145.70),
 (1796725353,0.13,24.97,102.64,95.87),
 (1796725357,0.15,24.97,103.87,96.12),
 (1796725362,0.07,24.97,109.04,96.12),
 (1796725366,0.08,24.97,109.40,96.12),
 (1796725370,0.07,24.97,105.44,96.38),
 (1796725374,0.07,24.97,110.99,96.38),
 (1796725378,0.08,24.97,104.52,96.13),
 (1796725382,0.04,24.97,102.56,96.13),
 (1796725386,0.09,24.97,102.75,96.13),
 (1796725390,0.06,24.97,106.48,96.13),
 (1796725394,0.07,24.97,105.92,96.13),
 (1796725399,0.03,24.97,104.92,96.14),
 (1796725403,0.07,24.97,104.58,96.14),
 (1796725407,0.07,24.97,104.13,96.14),
]

t0 = datos[0][0]
t = [d[0] - t0 for d in datos]
e2term_cpu = [d[1] for d in datos]
submgr_mem = [d[2] for d in datos]
pxr_mem = [d[4] for d in datos]

# Ventana de ataque (entrada y salida de la xApp maliciosa)
ini = 1796725283 - t0   # salto de CPU/memoria del runner
fin = 1796725353 - t0   # el runner libera memoria, e2term vuelve a ~0

coma = FuncFormatter(lambda v, p: ("%g" % v).replace(".", ","))

az = "#1f4e79"
rojo = "#b22222"
verde = "#2e7d32"
gris = "#cfd8dc"

fig, (ax1, ax2, ax3) = plt.subplots(3, 1, figsize=(9.2, 8.4), sharex=True)

for ax in (ax1, ax2, ax3):
    ax.axvspan(ini, fin, color=gris, alpha=0.6, zorder=0)
    ax.grid(True, alpha=0.3, linewidth=0.6)

# Panel 1: CPU de e2term (enrutado de indicaciones)
ax1.plot(t, e2term_cpu, color=rojo, linewidth=1.8, marker="o", markersize=3)
ax1.set_ylabel("CPU e2term (%)")
ax1.set_title("Escenario 09 - impacto de la avalancha de suscripciones en la plataforma del RIC",
              fontsize=12, fontweight="bold", pad=12)
ax1.yaxis.set_major_formatter(coma)
ax1.annotate("reposo ~0 %", xy=(30, 0.1), xytext=(30, 1.6),
             fontsize=9, color="#555")
ax1.annotate("ataque: 3-5 % sostenido\n(enruta 20 flujos de indicaciones)",
             xy=(100, 4.3), xytext=(100, 2.2), fontsize=9, color=rojo,
             ha="center")

# Panel 2: memoria de submgr (estado de suscripcion retenido)
ax2.plot(t, submgr_mem, color=az, linewidth=1.8, marker="o", markersize=3)
ax2.set_ylabel("Memoria submgr (MiB)")
ax2.yaxis.set_major_formatter(coma)
ax2.annotate("+5 MiB que NO se liberan\n(estado de 20 suscripciones)",
             xy=(150, 24.97), xytext=(95, 20.3), fontsize=9, color=az,
             ha="center",
             arrowprops=dict(arrowstyle="->", color=az, lw=1))

# Panel 3: memoria del runner (huella de la propia xApp maliciosa)
ax3.plot(t, pxr_mem, color=verde, linewidth=1.8, marker="o", markersize=3)
ax3.set_ylabel("Memoria xApp (MiB)")
ax3.set_xlabel("Tiempo de sesion (s)")
ax3.yaxis.set_major_formatter(coma)
ax3.annotate("+75 MiB durante el ataque,\nliberados al desuscribirse",
             xy=(110, 148), xytext=(55, 118), fontsize=9, color=verde)

# Etiqueta de la banda de ataque
ax1.text((ini + fin) / 2, ax1.get_ylim()[1] * 0.92, "ATAQUE",
         ha="center", va="top", fontsize=9, fontweight="bold", color="#444")

fig.tight_layout()
fig.savefig("/mnt/user-data/outputs/escenario09/resultado_xapp_maliciosa.png",
            dpi=150, bbox_inches="tight")
print("figura guardada")
