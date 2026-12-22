# Escenarios de ataque

Cada carpeta `NN-nombre/` es un escenario de ataque independiente sobre el
laboratorio 5G Open RAN. El script principal de cada uno es `ataque.sh`, que
levanta lo que necesita, ejecuta el ataque en una sesión de tres fases
(normal, ataque, normal) y guarda las métricas y capturas en `data/`.

## `_comun.sh`

Es un fichero de funciones compartidas que **no se ejecuta solo**: los scripts
de escenario lo cargan al principio con

```bash
source escenarios/_comun.sh
```

Antes, cada `ataque.sh` traía su propia copia de los mensajes de color y de la
espera del E2. Eso provocó un problema real: la espera del E2 se corrigió en
unos escenarios y en otros no (el 01 se quedó reiniciando la DU, que tumba los
terminales). Al tener una sola copia aquí, un arreglo vale para todos.

Contiene:

- **Mensajes de color.** Las variables `VERDE`, `AMAR`, `ROJO`, `NC` y las
  funciones `ok`, `avis`, `err` para imprimir `[OK]`, `[AVISO]` y `[FALLO]`.
- **`e2_conectados`.** Devuelve cuántos nodos E2 están en estado `CONNECTED`
  según el `e2mgr` del RIC.
- **`e2_nombre_nodo`.** Devuelve el `inventoryName` del primer nodo E2, por
  ejemplo `gnbd_999_070_00019b_0`.
- **`espera_e2 [min_nodos] [timeout_s]`.** Espera a que el E2 de la DU conecte
  con el RIC. Por defecto espera 2 nodos durante 90 s. La idea clave: **nunca
  reinicia la DU**, porque eso tumbaría las sesiones de los terminales y la
  prueba se quedaría sin datos. Si pasado el tiempo no hay conexión, reinicia
  solo `e2term` (lado RIC, que no toca los terminales) y espera una segunda
  ventana. Devuelve 0 si al final hay al menos `min_nodos` conectados.

## Cómo lo usa un escenario

El patrón típico, una vez cargado el común, es:

```bash
if docker ps --format '{{.Names}}' | grep -q '^ric_e2mgr$'; then
    espera_e2 2 90
    if [ "$(e2_conectados)" -ge 2 ]; then
        E2_NODO=$(e2_nombre_nodo)
        # ... copiar la xApp y seguir
    else
        avis "El E2 no conectó; la sesión seguirá sin métricas KPM"
    fi
fi
```

## Importante

Como `_comun.sh` se carga con una ruta relativa a la raíz del repositorio
(`escenarios/_comun.sh`), los scripts hacen `cd` a la raíz antes de cargarlo.
Si ejecutas un escenario desde otra carpeta, hazlo con su ruta completa
(`./escenarios/08-agotamiento-recursos/ataque.sh`) y el `cd` interno se encarga
del resto.
