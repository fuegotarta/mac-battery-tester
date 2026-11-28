# Mac Battery tester

Herramienta portátil en español para talleres que prueban baterías de MacBook. Funciona con utilidades incluidas en macOS, Intel y Apple Silicon; el cliente no requiere instalaciones adicionales.

[Descargar versión de prueba](https://github.com/fuegotarta/mac-battery-tester/releases/tag/v0.3.0-beta.1).

**Versión 0.3.0 — pruebas automáticas aprobadas en Linux y macOS Intel/Apple Silicon; descarga física pendiente.** No hay un VPS de producción configurado y no se transmiten datos por defecto.

## Ejecutar en una Mac

1. Copiar la carpeta completa `client/Mac Battery Tester` al Escritorio del macOS externo u otra carpeta con escritura.
2. Abrir `Iniciar prueba.command`, desconectar alimentación y elegir carga moderada o máxima.
3. Confirmar con **`y` minúscula + Enter**. Mantener Terminal y la tapa abiertos.
4. La pantalla permanece encendida y se evita la suspensión por inactividad. macOS mantiene su protección por batería crítica.
5. Tras encender o despertar, abrir `Consultar resultados.command` para recuperar informes. Para finalizar antes, usar `Detener prueba.command`.

Si Finder indica que un `.command` no es ejecutable, ejecutar `chmod +x` sobre los `.command`, o abrirlo mediante `/bin/bash` desde Terminal. El motor y sus archivos auxiliares deben permanecer juntos.

Cada Mac tiene una carpeta por serie y modelo bajo `Resultados`, con especificaciones y pruebas independientes. Los resultados se crean con permisos de lectura/escritura entre cuentas del taller. `Reparar permisos.command` puede pedir credenciales de administrador para carpetas antiguas de otra cuenta. El software no prepara el arranque externo: el macOS del disco debe ser compatible y estar autorizado en cada Mac.

## Informes

- `Informe.txt`: autonomía observada y estado estimado explicado.
- `Estado_bateria.txt` y `Estimacion_bateria.json`: capacidad conservada, método, ciclos y referencia del modelo.
- `Mediciones.csv`: curva completa de descarga y sensores disponibles.
- `Especificaciones.txt`: identificación, hardware y batería capturados para esa prueba.
- `Diagnostico_bateria.json`: resumen local que conserva la serie del equipo.

El motor prioriza el porcentaje explícito de capacidad máxima que informa macOS. Si no existe, usa capacidad máxima/capacidad de diseño solo cuando ambas tienen escala de capacidad y no son porcentajes. No confunde `MaxCapacity=100` de Apple Silicon con 100 mAh. Las referencias de ciclos se seleccionan por modelo; un modelo ambiguo o desconocido no recibe un límite inventado.

El 80% es una orientación de capacidad, no una certificación ni una garantía de autonomía. Los ciclos no equivalen a porcentaje de vida restante. Las horas de esta carga de CPU no se comparan con publicidad de navegación o video. [Metodología y límites](docs/METODOLOGIA.md).

## Recopilación voluntaria para investigación

La distribución viene sin servidor habilitado. Cuando el responsable configure una URL HTTPS en `Servidor.txt`, se ofrece una autorización separada por prueba. Enter permite probar sin enviar nada; solo `y` autoriza el aporte.

Se envía una lista cerrada de campos: modelo, arquitectura, macOS, perfil y procesos de carga, duración, porcentajes, ciclos, capacidades estimadas y una curva numérica reducida. No se envían series, UUID del equipo, usuario, ruta local ni archivos de hardware completos. Se usa un identificador aleatorio por prueba; no permite deduplicar físicamente una Mac entre aportes.

El envío ocurre después de la prueba o al recuperar/consultar; si falla la conexión queda pendiente y se reintenta. No se manda a otra URL si cambió el destino autorizado. Los resultados locales siempre se conservan. [Privacidad](client/Mac%20Battery%20Tester/Privacidad.txt) y [servidor](docs/VPS.md).

El servidor guarda SQLite y permite exportación y estadísticas privadas. **Los aportes públicos no están verificados ni generan automáticamente una nueva puntuación de salud.** Antes de publicar referencias de autonomía se necesitan controles, agrupación por condiciones, validación y datos suficientes.

## Desarrollo y pruebas

El servidor requiere Node.js 24; usa HTTP y SQLite incluidos en Node, sin paquetes npm externos. Las pruebas solo usan fixtures y conexiones locales, nunca descargan una batería real:

```sh
bash tests/diagnosis.sh
node --test tests/server.test.mjs tests/payload.test.mjs
```

GitHub Actions ejecuta estas comprobaciones en Linux y macOS. El efecto físico de la carga, sensores y suspensión crítica todavía necesita pruebas reales. [Validación](docs/VALIDACION.md).

## Publicación

Repositorio de destino: [fuegotarta/mac-battery-tester](https://github.com/fuegotarta/mac-battery-tester), con título **Mac Battery tester**. Contiene cliente, servidor y pruebas. No se incluyen datos privados del taller ni el correo de la cuenta.

La licencia MIT está propuesta en `LICENSE-MIT.propuesta.txt` y pendiente de confirmación; todavía no hay una licencia definitiva en `LICENSE`. Ver [PUBLICAR.md](docs/PUBLICAR.md).

## Fuentes

- [Apple: ciclos máximos por modelo](https://support.apple.com/102888).
- [Apple: condición de batería y servicio](https://support.apple.com/108376).
- [Identificar MacBook Pro](https://support.apple.com/108052), [MacBook Air](https://support.apple.com/102869), [MacBook](https://support.apple.com/103257).

No es una herramienta de Apple ni un diagnóstico oficial de servicio.
