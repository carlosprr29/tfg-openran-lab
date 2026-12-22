# Generar las gráficas de los escenarios

Las gráficas no están hechas a mano. Salen de scripts de Python (matplotlib)
que leen el `metricas.csv` que el laboratorio graba al correr cada ataque. Para
no acordarte de los argumentos de Python, tienes un único script que lo lanza:

```bash
./generar_graficas.sh <NN> [sesion]
```

- `NN` = escenario: `01 04 05 05m 06 07 08 09` (05 = envenenamiento scale,
  05m = enmascaramiento hold).
- `sesion` = carpeta concreta de `data/escenarios/`. Si no la pones, coge la
  más reciente de ese escenario.

Ejemplos:

```bash
./generar_graficas.sh 01      # series + curva de detectabilidad del 01
./generar_graficas.sh 04      # series del jamming
./generar_graficas.sh 09      # figura de resultado de la xApp
```

Esto es lo mismo que hacía el escenario 01 al terminar su `ataque.sh`: llamaba
a `./graficas.py` con la sesión recién grabada.

## Instalación

Deja estos cuatro ficheros en la **raíz del repo** (junto a `graficas.py`):

```
generar_graficas.sh
graficas.py
curva_intensidad.py
plot_resultado_09.py
```

Y las dependencias de Python. En Ubuntu reciente, con apt:

```bash
sudo apt install python3-matplotlib python3-pandas python3-numpy
```

(Si prefieres un entorno virtual: `python3 -m venv ~/venv-tfg`,
`source ~/venv-tfg/bin/activate`, `pip install matplotlib pandas numpy`.)

## Qué hace cada script por debajo

**`graficas.py`** — series temporales de una sesión: caudal, retardo y volumen
de los tres terminales, y la comparativa normal vs ataque. Funciona para
cualquier escenario, porque todos escriben el mismo `metricas.csv`.

**`curva_intensidad.py`** — curva de detectabilidad: para cada intensidad de un
barrido calcula el factor de subida de una métrica en la ventana de ataque
respecto al tráfico normal (`media_ataque / mediana_normal`) y lo dibuja frente
a la intensidad. El título y el eje X se pasan por argumento:

```bash
./curva_intensidad.py 01-ue-comprometido 2 DRB.UEThpUl
```

**`plot_resultado_09.py`** — figura de resultado del escenario 09. Lleva los
datos reales de la ejecución dentro, así que rehace la figura sin tocar el
laboratorio. Comprobado: sale píxel a píxel igual que la de la memoria.

## Qué puede regenerar el .sh y qué no (claro y honesto)

| Escenario | Series temporales | Figura especial de la memoria |
|-----------|-------------------|-------------------------------|
| 01        | sí                | curva de detectabilidad: **sí** |
| 04        | sí                | curva (eje = nivel de ruido): script propio no guardado |
| 05 / 05m  | sí                | curva (factor de veneno): script propio no guardado |
| 06        | sí                | curva (eje = intervalo/nº atacantes): script propio no guardado |
| 07        | sí                | barrido (eje = nº conexiones) y capturas de Wireshark: no salen de aquí |
| 08        | sí                | resultado de una ejecución: script propio no guardado |
| 09        | sí                | figura de resultado: **sí** (`plot_resultado_09.py`) |

En resumen: el `.sh` te da las **series temporales de todos** los escenarios (que
son la evidencia base: se ve el antes, el durante y el después), la **curva del
01** y el **resultado del 09**. De las curvas de 04/05/06/07 y el resultado del
08 solo quedaron los PNG; el script exacto que los dibujó, con su eje propio, no
se guardó.

Si quieres recuperar alguno de esos, es rápido: dime el escenario y pásame los
datos de esa ejecución (el CSV o la salida), y lo dejo como el del 09, un script
que lo rehace igual. Las curvas también se pueden rehacer volviendo a lanzar el
`barrido.sh` del escenario para regenerar sus CSV.

Las capturas de Wireshark del 07 no son gráficas de script: son pantallazos de
la interfaz. Se rehacen abriendo el `.pcap` con el mismo filtro.
