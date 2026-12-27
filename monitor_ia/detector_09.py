#!/usr/bin/env python3
# Detector de xApp maliciosa (escenario 09): abuso de la plataforma RIC.
# Un xApp malicioso crea muchas suscripciones E2 con periodo de informe abusivo,
# saturando la mensajeria del RIC. La senal esta en la salud de los contenedores
# del RIC (ric_metricas.csv), con dos indicadores que se corroboran:
#   A. CPU de ric_e2term: es el contenedor que procesa los mensajes E2, asi que
#      su CPU se dispara con el aluvion de indicaciones.
#   B. Memoria del python_xapp_runner: el xApp malicioso corre ahi y su huella de
#      memoria crece durante el ataque.
# Umbral por sesion, aprendido del tramo normal de esa misma sesion (adaptativo).
# Se marca la sesion como ataque si cualquiera de las dos señales se dispara en
# la ventana central.
#
# La ventana de ataque de cada sesion se lee del README (linea "epoch -> epoch").
# Ese dato solo se usa para separar normal/ataque al medir; la decision la toma
# el detector mirando los recursos, no la etiqueta.
#
# Nota: un xApp malicioso que NO llega a suscribirse (ataque fallido) no deja
# huella en los recursos, y el detector no lo marca. Eso es correcto: responde al
# ataque real, no a la mera presencia del proceso.
#
# Ejecutar:  python3 detector_09.py   (desde cualquier sitio)

import csv, glob, os, re
import statistics as st

AQUI = os.path.dirname(os.path.abspath(__file__))
ESCEN = os.path.join(AQUI, "..", "data", "escenarios")

def a_mib(x):
    x = x.strip()
    for u, f in (("MiB", 1), ("GiB", 1024), ("KiB", 1/1024)):
        if x.endswith(u):
            return float(x[:-3]) * f
    try:
        return float(x)
    except ValueError:
        return None

def ventana(readme):
    for l in open(readme):
        m = re.search(r"(\d{10})\s*->\s*(\d{10})", l)
        if m:
            return int(m.group(1)), int(m.group(2))
    return None

def serie(rows, contenedor, campo, conv):
    normal, ataque = [], []
    for x in rows:
        if x["contenedor"] != contenedor:
            continue
        v = conv(x[campo])
        if v is None:
            continue
        dentro = a <= int(x["epoch"]) <= b
        (ataque if dentro else normal).append(v)
    return normal, ataque

print(f"{'sesion':40} {'e2term CPU':>12} {'xrunner mem':>14}  veredicto")
for ruta in sorted(glob.glob(os.path.join(ESCEN, "09-xapp-maliciosa-*", "ric_metricas.csv"))):
    carpeta = os.path.dirname(ruta)
    v = ventana(os.path.join(carpeta, "README.md"))
    if not v:
        continue
    a, b = v
    rows = list(csv.DictReader(open(ruta)))

    cpu_n, cpu_a = serie(rows, "ric_e2term", "cpu_pct", lambda s: float(s))
    mem_n, mem_a = serie(rows, "python_xapp_runner", "mem", a_mib)
    if not cpu_n or not cpu_a:
        continue

    # Umbrales por sesion, aprendidos del tramo normal
    umb_cpu = max(st.mean(cpu_n) + 3 * st.pstdev(cpu_n), 1.0)   # CPU %
    umb_mem = st.mean(mem_n) * 1.25 if mem_n else 1e9           # +25% de memoria

    senal_A = any(c > umb_cpu for c in cpu_a)
    senal_B = any(m > umb_mem for m in mem_a)
    ataque = senal_A or senal_B

    quien = ",".join(([f"e2term {max(cpu_a):.1f}%"] if senal_A else [])
                     + ([f"mem {max(mem_a):.0f}M"] if senal_B else []))
    print(f"{os.path.basename(carpeta):40} {st.mean(cpu_n):>5.1f}->{st.mean(cpu_a):<5.1f} "
          f"{st.mean(mem_n):>6.0f}->{st.mean(mem_a):<6.0f}M  "
          f"{'ATAQUE' if ataque else '-':8} {quien}")
