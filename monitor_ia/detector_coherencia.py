#!/usr/bin/env python3
# Detector de coherencia (escenario 05: enmascaramiento y envenenamiento).
# Compara lo que el UE REPORTA con lo que de verdad pasa (columnas _real).
# En fase normal coinciden; cuando el atacante amaña las metricas, dejan de
# coincidir. Esto no es machine learning, es una comprobacion de consistencia,
# que es justo lo que pide este ataque.
#
# Nota honesta para la memoria: en el laboratorio tenemos el valor real porque
# el simulador lo conoce. En una red real no tendrias esa verdad directa; habria
# que cruzar el dato reportado con otra medida independiente (p.ej. los contadores
# del propio DU). El principio es el mismo: avisar cuando dos fuentes que
# deberian coincidir no lo hacen.
#
# Ejecutar:  python3 detector_coherencia.py   (desde cualquier sitio)

import csv, glob, os

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")
KPM = ["DRB.UEThpDl", "DRB.UEThpUl", "DRB.RlcSduDelayDl", "DRB.RlcDelayUl",
       "DRB.RlcSduTransmittedVolumeDL", "DRB.RlcSduTransmittedVolumeUL"]
TOL = 0.10          # margen del 10% para el ruido normal de medida

def incoherente(r):
    # True si algun KPM reportado se aparta del real mas del margen
    for c in KPM:
        try:
            rep = float(r.get(c, "") or 0)
            real = float(r.get(c + "_real", "") or 0)
        except ValueError:
            continue
        denom = max(abs(real), abs(rep), 1.0)
        if abs(rep - real) / denom > TOL:
            return True
    return False

def evaluar(patron):
    det_at = tot_at = det_n = tot_n = 0
    for ruta in sorted(glob.glob(os.path.join(ESCEN, patron, "metricas.csv"))):
        for r in csv.DictReader(open(ruta)):
            if "DRB.UEThpUl_real" not in r:
                continue
            try:
                t = float(r["t_rel"])
            except (KeyError, ValueError):
                continue
            if t < 55:                                  # normal, todos los UE
                tot_n += 1; det_n += incoherente(r)
            elif 60 <= t <= 120 and r.get("ue_id") == "2":   # ataque, UE3
                tot_at += 1; det_at += incoherente(r)
    return det_at, tot_at, det_n, tot_n

print("Detector de coherencia (reportado vs real) en el escenario 05:\n")
falsas = normales = 0
for nombre, patron in [("enmascaramiento", "05-enmascaramiento-*"),
                       ("envenenamiento", "05-envenenamiento-*")]:
    da, ta, dn, tn = evaluar(patron)
    falsas += dn; normales += tn
    if ta:
        print(f"  {nombre:16} deteccion UE3 en ataque: {da}/{ta} = {da/ta:.0%}")

print(f"\n  Falsas alarmas (filas normales): {falsas}/{normales} = {falsas/normales:.0%}")
