# Servidor de recopilación — preparado, no desplegado

El dominio y el sistema del VPS todavía no están definidos. Esta versión incluye un servicio de ejemplo; **no se ha instalado ni conectado a un VPS**. El cliente distribuido queda sin URL habilitada.

## Arquitectura

Cliente macOS → HTTPS → proxy inverso con TLS → Node.js 24 en loopback → SQLite persistente. El cliente continúa sin conexión. No se incluyen secretos de administración en el programa público.

El receptor admite aportes públicos tras el consentimiento registrado por el cliente. Una API pública no puede probar por sí sola que un aporte sea auténtico ni que el consentimiento no haya sido fabricado; se rechazan campos desconocidos y formatos inválidos, se limitan peticiones/cuerpo/cuotas y los datos se tratan como no verificados.

## Configuración futura en Linux

Elegir dominio y apuntarlo al VPS. Instalar Node.js 24 y un proxy HTTPS como Caddy. Crear un usuario de servicio sin privilegios y un directorio de datos privado. Ejecutar el servicio con ese usuario, nunca como root. Copiar el código de `server` a una carpeta del servidor y gestionar el proceso con el supervisor del sistema.

Crear dos secretos distintos sin ponerlos en GitHub:

```sh
node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))"
```

Ejecutar ese comando dos veces. Usar un resultado para `ADMIN_TOKEN` y el otro para `DELETION_SECRET`. Mantener este último estable para que sigan funcionando los recibos de eliminación. Completar las variables de `.env.example` en un archivo privado. Node no carga `.env` implícitamente:

```sh
node --env-file=.env server.mjs
```

El servicio falla si faltan secretos distintos de 32 caracteres o más. No dejar los valores de ejemplo. El archivo `.env`, la base y los backups no deben tener acceso público. Cuando el servicio se ejecute directamente, usar `HOST=127.0.0.1` y un puerto interno; exponer al exterior solo el proxy HTTPS. El acceso administrativo usa un token bearer largo.

Configurar el proxy con `Caddyfile.example`, reemplazando el dominio. El ejemplo no habilita access logs. Si se habilitan en el proxy o hosting, declarar qué datos se conservan y por cuánto tiempo. `TRUST_PROXY=1` solo debe usarse con un proxy controlado en loopback que sobrescriba cabeceras de IP de clientes; de otra forma dejar 0. El limitador conserva hashes temporales en memoria, no IP en SQLite.

### Alternativa Docker

`Dockerfile` y `compose.example.yaml` están incluidos como ejemplos y aún no se probaron con Docker en este equipo. Crear `server/data` con dueño UID/GID 1000 del usuario `node` del contenedor y permiso 700. Ajustar `.env`; el archivo compose sobreescribe host/ruta de datos para el contenedor:

```sh
docker compose -f compose.example.yaml up -d --build
```

El puerto publicado queda ligado a loopback. Configurar HTTPS delante. Con este ejemplo el limitador de conexión agrupa los aportes bajo la conexión del proxy; ajustar la topología antes de una distribución grande. No abrir el puerto interno directamente a Internet.

## Endpoints

| Método y ruta | Acceso | Resultado |
| --- | --- | --- |
| GET `/healthz` | público | disponibilidad, sin datos |
| POST `/v1/reports` | público limitado | valida y guarda un aporte; 201 nuevo, 200 reintento idéntico |
| DELETE `/v1/reports/ID` | token del recibo o administrador | elimina el aporte de la base activa |
| GET `/v1/export.ndjson` | administrador | exporta datos para análisis |
| GET `/v1/stats?model=…&profile=…&app_version=…` | administrador | grupos y medianas descriptivas, nunca una referencia validada |

Los tokens se envían en `Authorization: Bearer TOKEN`. El POST devuelve `deletion_token`; el cliente lo guarda en `Recibo_envio.json`. No se publica esa clave. La exportación contiene la fecha de recepción del servidor y datos reducidos, sin series de hardware ni dirección IP.

El límite por petición es 256 KiB y hasta 2048 puntos por curva. Hay un máximo configurable de informes y de nuevos aportes diarios. Los reintentos con el mismo ID y contenido no duplican registros. Cambiar contenido bajo el mismo ID da 409; no se sobrescribe silenciosamente un aporte.

## Retención, copia y eliminación

Por defecto se conservan 365 días y hasta 100000 informes. El purgado por antigüedad ocurre durante nuevos ingresos, como máximo una vez por hora. Si el servicio no recibe aportes, no se ejecuta un purgado de fondo: programar un mantenimiento si la política requiere plazos estrictos. Ajustar `RETENTION_DAYS`, cuotas y política antes de habilitar la distribución.

Hacer backups consistentes usando la API de backup de SQLite o con el servicio detenido; no copiar únicamente el archivo principal mientras WAL esté activo. Probar la restauración. Guardar también `DELETION_SECRET` en una copia privada para que los recibos sobrevivan a una restauración. Definir la expiración de backups y cómo tratar eliminaciones restauradas.

La eliminación de la base activa no elimina todas las copias históricas. Ni la política ni el contacto del responsable están publicados todavía: deben completarse antes de habilitar aportes para terceros.

## Activar el cliente cuando haya dominio

1. Verificar TLS, base persistente, backups, cuotas, exportación, eliminación y aviso de privacidad.
2. Completar identidad/contacto del responsable y retención en `Privacidad.txt`.
3. Escribir una URL real en el archivo local ignorado por Git `client/Mac Battery Tester/Servidor.txt`:
   `https://tu-dominio/v1/reports`.
4. Distribuir esa configuración con un paquete de cliente. Nunca incluir tokens administrativos.
5. Confirmar que Enter no transmite y que `y` autoriza únicamente la prueba y destino mostrados.

El programa no usa contraseñas, cookies de GitHub ni números de serie como claves de autenticación. Las estadísticas no actualizan automáticamente el informe de estado: primero hay que validar los datos y la metodología.
