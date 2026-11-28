# Publicación en GitHub

Nombre visible: **Mac Battery tester**. Repositorio previsto: `fuegotarta/mac-battery-tester`. El contenido se prepara sin mediciones del taller ni secretos. El cliente queda sin URL de producción.

Antes de declarar el proyecto bajo MIT, confirmar esa licencia propuesta y renombrar `LICENSE-MIT.propuesta.txt` a `LICENSE`, quitando la primera línea explicativa. El correo facilitado en la conversación no se incorpora al proyecto público.

Revisar el contenido de Git antes de subirlo. Debe contener código, ejemplos, documentación y tests; nunca `Resultados`, `.test-output`, bases de datos, `.env`, `Servidor.txt` local ni recibos de aportes.

La cuenta de destino es `fuegotarta`. Para nuevas publicaciones, verificar el acceso al repositorio antes de enviar cambios. En GitHub el nombre técnico usa guiones; el título en README conserva el nombre solicitado. No hace falta configurar VPS para publicar el código: el cliente funciona localmente y la recopilación queda apagada.

La automatización `.github/workflows/tests.yml` valida fixtures en Linux y macOS. No ejecuta una descarga de batería en un runner. Para distribuir un release, empaquetar el cliente con permisos ejecutables Unix en `.command` y `Motor.sh`, e incluir todos los `.awk`, `.tsv` y avisos. Puede utilizarse `node tools/package.mjs` desde la raíz del repositorio.

Mantener separados el ZIP de usuario y el código del servidor. La carpeta Resultados debe llegar vacía; el servidor y sus secretos no se distribuyen dentro del cliente. Los aportes de usuarios no se publican automáticamente con el repositorio ni con los releases.
