#!/usr/bin/env python3
"""Envenenamiento (escenario 05, modo scale): coherencia entre metricas.

Si el atacante envenena solo el caudal, el cociente caudal/volumen reportado se
desvia de 1 (recta roja) y, al pasar el limite de lo normal, se detecta. Si
envenena caudal y volumen de forma coherente, el cociente se queda en 1 (recta
azul) y es invisible. El limite (1 + 2 sigma) sale de la variacion real del
cociente en el trafico sin envenenar.
"""
import csv, glob, os, statistics
import matplotlib.pyplot as plt

UE = "2"
CAUDAL = "DRB.UEThpUl"
VOLUMEN = "DRB.RlcSduTransmittedVolumeUL"

ses = sorted(s for s in glob.glob("data/escenarios/05-envenenamiento-*")
             if os.path.isfile(os.path.join(s, "metricas.csv")))[-1]
ratios = []
with open(os.path.join(ses, "metricas.csv")) as f:
    for fila in csv.DictReader(f):
        if fila.get("ue_id") != UE:
            continue
        try:
            t = float(fila["t_rel"]); c = float(fila[CAUDAL]); v = float(fila[VOLUMEN])
        except (ValueError, KeyError):
            continue
        if 10 <= t < 55 and v > 0:    # tramo normal sin envenenar, saltando el arranque
            ratios.append(c / v)

media = statistics.mean(ratios)
rel = statistics.pstdev(ratios) / media        # sigma relativo del cociente
umbral = 1 + 2 * rel                            # factor a partir del cual se sale de la banda
print(f"cociente normal: media={media:.4g}  sigma_rel={rel:.3f}")
print(f"detectable a partir de factor {umbral:.3f}")

factores = [0.9 + 0.006 * i for i in range(101)]   # eje X de 0.9 a 1.5
os.makedirs("figuras_memoria", exist_ok=True)
plt.figure(figsize=(9, 5.5))
plt.plot(factores, factores, color="tab:red", label="Envenenar solo el caudal")
plt.plot(factores, [1] * len(factores), color="tab:blue", label="Envenenar caudal y volumen a la vez")
plt.axhline(umbral, ls="--", color="tab:green", label=f"limite de lo normal ({umbral:.3f})")
plt.plot(umbral, umbral, "o", color="tab:red")
plt.annotate(f"detectable a partir de\nfactor {umbral:.3f}", (umbral, umbral),
             textcoords="offset points", xytext=(25, 8), color="tab:red")
plt.xlabel("Factor de envenenamiento")
plt.ylabel("Cociente caudal/volumen reportado (normalizado a lo normal)")
plt.title("La coherencia entre metricas caza el envenenamiento ingenuo")
plt.legend(); plt.grid(True, alpha=0.3)
plt.tight_layout()
plt.savefig("figuras_memoria/curva_veneno.png", dpi=120)
print("Guardada en figuras_memoria/curva_veneno.png")
