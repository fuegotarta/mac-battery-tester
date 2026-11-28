# Validación de la versión 0.3.0

Fecha: 28 de noviembre de 2026. Entorno local: Windows, Bash de Git y Node.js 24. No se dispuso de hardware Mac ni de VPS real.

## Verificado

- Motor de estimación con fixtures Intel/Apple Silicon: 88% calculado a partir de 4400/5000, prioridad del porcentaje de macOS y condición de servicio.
- `MaxCapacity=100` no se interpreta como 100 mAh.
- Datos insuficientes y modelos desconocidos no reciben un porcentaje o límite inventado. Se prueba también el límite antiguo de 500 ciclos y el modelo Air ambiguo.
- El archivo compartible generado realmente por awk cumple el esquema que acepta el servidor.
- Consentimiento negativo no transmite; consentimiento positivo persiste por prueba y destino.
- Fallo de red mantiene pendiente; un recibo con ID incorrecto no marca enviado; éxito conserva recibo y evita repetir el envío localmente.
- Cambio de destino no reenvía un aporte autorizado para otro servidor.
- Servidor HTTP probado exclusivamente en loopback: alta, reintento idempotente, conflicto, límites de cuerpo/cuotas, exportación privada, estadísticas privadas y eliminación por token del recibo.
- SQLite conserva registros después de cerrar y volver a abrir la base.
- Se rechazan campos personales desconocidos y datos inválidos; se rechazan secretos administrativos de ejemplo.
- ZIP con archivos completos, integridad verificada, permisos Unix de ejecución y exclusión de datos reales, pruebas temporales y secretos.

Las comprobaciones previas de CSV, recuperación, conexión del cargador, perfiles, pantalla encendida, permisos y separación de equipos se conservan y se ejecutan como regresión local al integrar esta versión.

## Pendiente

- Ejecución física en Mac Intel y Apple Silicon, disponibilidad de sensores, idiomas de Información del Sistema y suspensión crítica real.
- ACL/permisos entre cuentas sobre APFS/HFS+.
- Efecto real de mantener pantalla/sistema despiertos y consumo de los perfiles.
- HTTPS público, proxy, despliegue Docker y restauración de backups en el VPS del responsable.
- Crear/publicar el repositorio y ejecutar por primera vez GitHub Actions.
- Licencia definitiva, dominio e identidad/contacto del responsable de los datos.

No se enviaron mediciones a terceros. No se usó ningún número de serie de una Mac real en las pruebas. Los ejemplos contienen identificadores ficticios.
