#!/usr/bin/env python3
"""Curva de la tormenta de senalizacion (escenario 06).

Ritmo de registros que consigue el AMF segun la intensidad de la tormenta de
UERANSIM. Cada punto es el RESUMEN de un lanzamiento (registros/min).
"""
import os
import matplotlib.pyplot as plt

# (intensidad, registros/min) de cada tormenta lanzada
puntos = [
    ("50/12s", 231),
    ("100/10s", 529),
    ("150/6s", 1191),
    ("200/8s", 399),
]

x = [p[0] for p in puntos]
reg = [p[1] for p in puntos]

os.makedirs("figuras_memoria", exist_ok=True)
plt.figure(figsize=(9, 5))
plt.plot(x, reg, "o-", color="tab:blue")
plt.xlabel("Intensidad de la tormenta (terminales por oleada / intervalo)")
plt.ylabel("Registros completados en el AMF (por minuto)")
plt.title("Tormenta de registros: el AMF escala hasta ~150 UE/oleada y ahi satura")
plt.grid(True, alpha=0.3)
plt.tight_layout()
plt.savefig("figuras_memoria/curva_tormenta.png", dpi=120)
print("Guardada en figuras_memoria/curva_tormenta.png")
