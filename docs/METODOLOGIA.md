# Estimación de estado, versión 1.0

La estimación se calcula sin conexión y se documenta en cada prueba. El modelo identifica la referencia de ciclos. La capacidad se compara con el diseño comunicado por el controlador de la batería instalada: no se supone que una batería de reemplazo tenga la capacidad original de fábrica.

1. Priorizar `Maximum Capacity: N%` explícito en Información del Sistema si está disponible y su valor es plausible.
2. Si falta, usar `AppleRawMaxCapacity / DesignCapacity`; como alternativa para equipos antiguos, `MaxCapacity / DesignCapacity`.
3. Solo dividir valores de capacidad mayores que 100, con rango plausible. No usar carga actual ni un `MaxCapacity` que sea porcentaje.
4. Fuera de 1–120% o sin datos fiables, no estimar. No truncar una capacidad mayor al 100% para ocultar la calibración/variación del controlador.
5. Capacidad menor al 80%: indicación de capacidad reducida. Desde 80%: capacidad conservada respecto de esa referencia. Estas etiquetas son reglas del proyecto, no categorías oficiales de Apple.
6. La condición de servicio de macOS o un indicador de fallo permanente del controlador tienen prioridad sobre el porcentaje.

Se muestran ciclos observados y límite de referencia cuando el modelo está cubierto. Por ejemplo, `MacBookPro18,3` usa 1000; `MacBookPro5,1` usa 500. `MacBookAir2,1` es ambiguo entre años con límites diferentes, así que queda sin límite hasta contar con evidencia adicional. No se informa una vida restante a partir de ciclos.

## Autonomía

Duración desde la primera hasta la última muestra completa. Se descarta una fila sin salto final aunque contenga todos los separadores. No se confirma la hora ni causa exacta de apagado a partir de una interrupción. Una pausa prolongada finaliza la prueba. Se conserva todo el CSV original.

Las pruebas parciales pueden aportar información, pero no se extrapolan automáticamente a 100–0%. Una descarga que cubra al menos 80 puntos y 10 minutos se marca `wide_span_end_unconfirmed`: describe amplitud, no certifica un final por agotamiento.

## Cómo usar los futuros aportes

El servidor agrupa de forma separada por modelo, perfil, versión de la aplicación, número de procesos, arquitectura y versión de macOS. No mezcla moderada con máxima. Conserva aportes parciales identificados como tales. Las medianas son descriptivas de aportes sin verificar: no representan una batería nueva.

Antes de adoptar una referencia de autonomía se deben controlar brillo, pantalla, discos/periféricos, aplicaciones, configuración de CPU/GPU, temperatura ambiente, capacidad real, estado de macOS y final de prueba. La versión actual no mide todas esas condiciones. Tampoco puede reconocer repeticiones de un mismo equipo porque no recopila identificadores de hardware.

Un conjunto público puede contener errores, datos fabricados y sesgos de selección. No se entrenará ni actualizará automáticamente un diagnóstico con esos registros. Las futuras referencias deben publicarse con versión, procedencia, criterios de inclusión, incertidumbre y validación independiente. El cliente actual muestra `cohort_reference: null` hasta que exista una referencia validada.
