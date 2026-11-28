#!/bin/bash
set -e
HERE=$(cd "$(dirname "$0")/.." && pwd)
source "$HERE/client/Mac Battery Tester/Motor.sh"
TMP="$HERE/.test-output/diagnosis-$$"; mkdir -p "$TMP"
RUN="$TMP/prueba"; mkdir -p "$RUN"
cat > "$RUN/configuracion.txt" <<'EOF'
Serie de la Mac: SERIE-PRIVADA-NO-ENVIAR
Modelo: MacBookPro18,3
Arquitectura: arm64
macOS: 15.1.0
Perfil: moderada; procesos CPU: 4; ciclo activo/reposo: 1/1 segundos
EOF
printf 'cabecera\n1000,fecha,0,100,Battery,12000,-1000,250,30,-12,4000,4400,5000,100,No,No,0,1.2,100\n4600,fecha,3600,10,Battery,11000,-2000,250,40,-22,500,4400,5000,100,No,No,0,1.2,100\n' > "$RUN/Mediciones.csv"
printf '    "DesignCapacity" = 5000\n    "AppleRawMaxCapacity" = 4400\n    "MaxCapacity" = 100\n' > "$RUN/bateria-inicial.txt"
printf 'Fixture de especificaciones.\n' > "$RUN/Especificaciones.txt"
printf '12345678-1234-1234-1234-123456789abc\n' > "$RUN/id-compartir.txt"
estimate_report "$RUN" 'Recuperada tras interrupción sin cierre; causa sin confirmar'
grep -q '88.0%' "$RUN/Estado_bateria.txt"
grep -q '1000' "$RUN/Estado_bateria.txt"
! grep -q 'SERIE-PRIVADA' "$RUN/Compartir.json"
cp "$RUN/Estimacion_bateria.json" "$TMP/ratio.json"
cp "$RUN/Estado_bateria.txt" "$TMP/estado-ejemplo.txt"
cp "$RUN/Compartir.json" "$TMP/payload.json"
printf 'Maximum Capacity: 76%%\nCondition: Service Recommended\n' > "$RUN/Especificaciones.txt"
estimate_report "$RUN" 'Detenida por el usuario'
grep -q '"assessment":"service_recommended"' "$RUN/Estimacion_bateria.json"
grep -q '"capacity_health_pct":76' "$RUN/Estimacion_bateria.json"
printf 'vacío\n' > "$RUN/bateria-inicial.txt"
printf 'vacío\n' > "$RUN/Especificaciones.txt"
sed 's/MacBookPro18,3/Mac999,1/' "$RUN/configuracion.txt" > "$RUN/configuracion.tmp"; mv "$RUN/configuracion.tmp" "$RUN/configuracion.txt"
printf 'cabecera\n1000,fecha,0,50,Battery,,,,,,,,,100,,,,,\n' > "$RUN/Mediciones.csv"
estimate_report "$RUN" 'Detenida por el usuario'
grep -q '"capacity_health_pct":null' "$RUN/Estimacion_bateria.json"
grep -q '"cycle_limit":null' "$RUN/Estimacion_bateria.json"
sed 's/Mac999,1/MacBookPro5,1/' "$RUN/configuracion.txt" > "$RUN/configuracion.tmp"; mv "$RUN/configuracion.tmp" "$RUN/configuracion.txt"
estimate_report "$RUN" 'Detenida por el usuario'
grep -q '"cycle_limit":500' "$RUN/Estimacion_bateria.json"
sed 's/MacBookPro5,1/MacBookAir2,1/' "$RUN/configuracion.txt" > "$RUN/configuracion.tmp"; mv "$RUN/configuracion.tmp" "$RUN/configuracion.txt"
estimate_report "$RUN" 'Detenida por el usuario'
grep -q '"cycle_limit":null' "$RUN/Estimacion_bateria.json"
printf 'PASS: cociente 88%%, prioridad de macOS, serie excluida y modelo desconocido sin inventar salud.\n'
# Simula el transporte; nunca conecta a un servidor real.
SERVER_TEST="$TMP/cliente"; mkdir -p "$SERVER_TEST"; BASE="$SERVER_TEST"
printf 'https://colector.example/v1/reports\n' > "$BASE/Servidor.txt"
cp "$TMP/payload.json" "$RUN/Compartir.json"
printf 'finalizada\n' > "$RUN/estado.txt"
curl() {
    printf '%s\n' "$*" >> "$TMP/curl-log.txt"
    local previous arg output
    for arg in "$@"; do if [ "$previous" = --output ]; then output="$arg"; fi; previous="$arg"; done
    printf '{"accepted":true,"id":"%s","deletion_token":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}' "${MOCK_ID:-12345678-1234-1234-1234-123456789abc}" > "$output"
    printf '%s' "${HTTP_CODE:-201}"
}
send_report "$RUN"; [ ! -f "$TMP/curl-log.txt" ]
read() { share_answer=n; return 0; }
setup_consent; [ ! -f "$RUN/Consentimiento.txt" ]
read() { share_answer=y; return 0; }
uuidgen() { printf '12345678-1234-1234-1234-123456789abc\n'; }
setup_consent
HTTP_CODE=503; send_report "$RUN"; [ ! -f "$RUN/Enviado.txt" ]
HTTP_CODE=201; MOCK_ID=00000000-0000-0000-0000-000000000000; send_report "$RUN"; [ ! -f "$RUN/Enviado.txt" ]
unset MOCK_ID
HTTP_CODE=201; send_report "$RUN"; [ -f "$RUN/Enviado.txt" ]
before=$(wc -l < "$TMP/curl-log.txt"); send_report "$RUN"; [ "$(wc -l < "$TMP/curl-log.txt")" = "$before" ]
rm "$RUN/Enviado.txt"; printf 'https://otro.example/v1/reports\n' > "$BASE/Servidor.txt"
send_report "$RUN"; [ "$(wc -l < "$TMP/curl-log.txt")" = "$before" ]
printf 'PASS: consentimiento, rechazo sin autorización, reintento, deduplicación local y cambio de destino.\n'
for f in "$HERE/client/Mac Battery Tester/"*.command "$HERE/client/Mac Battery Tester/Motor.sh"; do bash -n "$f"; done
printf '%s\n' "$TMP" > "$HERE/.test-output/latest.txt"
