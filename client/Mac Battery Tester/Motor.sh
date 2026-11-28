#!/bin/bash
# Compatible con el Bash 3.2 incluido en macOS. Sin sudo ni instalaciones.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
# Resultados portátiles: lectura y escritura para las cuentas de los distintos equipos.
umask 000
BASE=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
RESULTS="$BASE/Resultados"
ROOT="$RESULTS"
LOCK="$RESULTS/.lock"
SERIAL=""; MODEL=""; PLATFORM=""; HOST_TOKEN=""; MACHINE_DIR=""
RUN=""; LOAD_PID=""; CAFFEINE_PID=""; OWN_LOCK=0
INTERVAL=10
APP_VERSION=0.3.0

server_url() {
    [ -f "$BASE/Servidor.txt" ] || return 1
    local url
    url=$(awk '!/^[[:space:]]*(#|$)/ {sub(/\r$/, ""); print; exit}' "$BASE/Servidor.txt")
    printf '%s' "$url" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?/v1/reports$' || return 1
    printf '%s\n' "$url"
}
setup_consent() {
    local url share_answer id
    url=$(server_url) || return 0
    printf '\nAPORTE VOLUNTARIO DE ESTA PRUEBA\nServidor receptor: %s\n' "$url"
    printf 'Se enviarán modelo, versión de macOS, perfil, ciclos, capacidad estimada y curva de descarga.\n'
    printf 'No se enviarán series, UUID del equipo, nombre de usuario ni informes originales.\n'
    printf 'El servidor recibe tu dirección IP al conectar. Consultá Privacidad.txt.\n'
    printf 'Se intentará enviar al finalizar o al recuperar; podés usarlo sin aportar datos.\n'
    printf '¿Autorizás el envío de esta prueba? y minúscula + Enter; Enter para no enviar: '
    read -r share_answer || return 0
    [ "$share_answer" = y ] || return 0
    id=$(uuidgen 2>/dev/null | tr '[:upper:]' '[:lower:]')
    printf '%s' "$id" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || return 1
    atomic "$RUN/id-compartir.txt" "$id" && atomic "$RUN/consentimiento-url.txt" "$url" &&
        atomic "$RUN/Consentimiento.txt" "version=1; autorizado=y; app=$APP_VERSION; fecha=$(date '+%Y-%m-%dT%H:%M:%S%z')" || return 1
}
estimate_report() {
    local dir="$1" state="$2" model battery spec id rows stride
    [ -f "$BASE/Diagnostico.awk" ] && [ -f "$BASE/Modelos.tsv" ] || return 1
    model=$(sed -n 's/^Modelo: //p' "$dir/configuracion.txt" | head -1)
    battery="$dir/bateria-inicial.txt"; [ -f "$battery" ] || battery=/dev/null
    spec="$dir/Especificaciones.txt"; [ -f "$spec" ] || spec=/dev/null
    id=""; [ ! -f "$dir/id-compartir.txt" ] || id=$(cat "$dir/id-compartir.txt")
    rows=$(wc -l < "$dir/Mediciones.csv"); stride=$(( (rows+1998)/1999 )); [ "$stride" -gt 0 ] || stride=1
    awk -v model="$model" -v status="$state" -v report_id="$id" -v complete="$rows" -v stride="$stride" \
        -v references="$BASE/Modelos.tsv" -v config="$dir/configuracion.txt" -v csv="$dir/Mediciones.csv" \
        -v battery="$battery" -v spec="$spec" -v text="$dir/Estado_bateria.txt.tmp.$$" \
        -v json="$dir/Estimacion_bateria.json.tmp.$$" -v payload="$dir/Compartir.json.tmp.$$" \
        -f "$BASE/Diagnostico.awk" "$BASE/Modelos.tsv" "$dir/configuracion.txt" "$battery" "$spec" "$dir/Mediciones.csv" || return 1
    mv -f "$dir/Estado_bateria.txt.tmp.$$" "$dir/Estado_bateria.txt" &&
        mv -f "$dir/Estimacion_bateria.json.tmp.$$" "$dir/Estimacion_bateria.json" || return 1
    if [ -f "$dir/Compartir.json.tmp.$$" ]; then mv -f "$dir/Compartir.json.tmp.$$" "$dir/Compartir.json"; fi
    return 0
}
send_report() {
    local dir="$1" url saved code id
    [ -f "$dir/Consentimiento.txt" ] && [ -f "$dir/Compartir.json" ] || return 0
    [ ! -f "$dir/Enviado.txt" ] || return 0
    [ -f "$dir/estado.txt" ] && [ "$(cat "$dir/estado.txt")" != en_curso ] || return 0
    url=$(server_url) || return 0
    saved=$(cat "$dir/consentimiento-url.txt" 2>/dev/null)
    [ "$url" = "$saved" ] || { printf 'Aporte pendiente: cambió el servidor autorizado; no se reenvía a otro destino.\n'; return 0; }
    id=$(cat "$dir/id-compartir.txt" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    printf '%s' "$id" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || return 0
    code=$(curl --silent --show-error --proto '=https' --tlsv1.2 --connect-timeout 5 --max-time 15 \
        --output "$dir/Respuesta_envio.tmp.$$" --write-out '%{http_code}' \
        --header 'Content-Type: application/json' --data-binary "@$dir/Compartir.json" "$url" 2>/dev/null)
    case "$code" in
      200|201)
        if grep -Eq '"accepted"[[:space:]]*:[[:space:]]*true' "$dir/Respuesta_envio.tmp.$$" &&
           grep -Eq "\"id\"[[:space:]]*:[[:space:]]*\"$id\"" "$dir/Respuesta_envio.tmp.$$" &&
           grep -Eq '"deletion_token"[[:space:]]*:[[:space:]]*"[0-9a-f]{64}"' "$dir/Respuesta_envio.tmp.$$"; then
            mv -f "$dir/Respuesta_envio.tmp.$$" "$dir/Recibo_envio.json"
            atomic "$dir/Enviado.txt" "Enviado al servidor autorizado; $(date '+%Y-%m-%dT%H:%M:%S%z')"
            printf 'Aporte enviado. Conservá Recibo_envio.json si necesitás solicitar su eliminación.\n'
        else rm -f "$dir/Respuesta_envio.tmp.$$"; printf 'Respuesta no válida; el aporte queda pendiente.\n'; fi;;
      *) rm -f "$dir/Respuesta_envio.tmp.$$"; printf 'No se pudo enviar (HTTP %s). Los datos locales se conservan; se reintentará al consultar.\n' "${code:-sin conexión}";;
    esac
    return 0
}

repair_results_permissions() {
    [ "$RESULTS" = "$BASE/Resultados" ] && [ ! -L "$RESULTS" ] || {
        printf 'Resultados debe ser una carpeta real junto al programa.\n'; return 1;
    }
    [ -d "$RESULTS" ] || return 0
    local failed=0
    # ACL antiguas o heredadas pueden denegar acceso aunque los bits Unix sean correctos.
    chmod -R -P -N "$RESULTS" 2>/dev/null || failed=1
    chmod -R -P a+rwX "$RESULTS" 2>/dev/null || failed=1
    return "$failed"
}
repair_with_admin() {
    [ -d "$RESULTS" ] || { printf 'Todavía no hay una carpeta de resultados para reparar.\n'; return 0; }
    repair_results_permissions && { printf 'Permisos de Resultados corregidos.\n'; return 0; }
    [ "$RESULTS" = "$BASE/Resultados" ] && [ ! -L "$RESULTS" ] && [ -d "$RESULTS" ] || return 1
    printf 'Hay resultados de otra cuenta o con acceso restringido.\n'
    printf 'Se corregirá únicamente esta carpeta y su contenido: %s\n' "$RESULTS"
    printf '¿Usar una cuenta administradora para repararlos? Escribí y minúscula + Enter: '
    local answer
    read -r answer || return 1
    [ "$answer" = y ] || return 1
    sudo /bin/chmod -R -P -N "$RESULTS" &&
        sudo /bin/chmod -R -P a+rwX "$RESULTS" || {
            printf 'No se pudieron corregir los permisos. Comprobá que el disco permita escritura.\n'; return 1;
        }
    printf 'Permisos de Resultados corregidos. No se cambió el propietario.\n'
}

atomic() { printf '%s\n' "$2" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; }
event() { printf '%s | %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >> "$RUN/eventos.txt"; }
signature() {
    local started
    started=$(ps -p "$1" -o lstart= 2>/dev/null) || return 1
    [ -n "$started" ] || return 1
    printf '%s | %s | %s\n' "$HOST_TOKEN" "$(sysctl -n kern.boottime 2>/dev/null)" "$started"
}
safe_name() { printf '%s' "$1" | tr -c 'A-Za-z0-9,._-' '_' | cut -c 1-100; }
identify() {
    SERIAL=$(printf '%s\n' "$PLATFORM" | awk -F'"' '/"IOPlatformSerialNumber" = / {print $4; exit}')
    MODEL=$(sysctl -n hw.model 2>/dev/null)
    local identity
    identity="$SERIAL"
    if [ -z "$identity" ]; then identity="SIN-SERIE-$HOST_TOKEN"; fi
    if [ "$identity" = SIN-SERIE- ]; then
        printf 'No se pudo leer serie ni UUID. Se cancela para evitar mezclar equipos.\n'
        return 1
    fi
    [ -n "$MODEL" ] || MODEL=MODELO-DESCONOCIDO
    MACHINE_DIR="$(safe_name "$identity") - $(safe_name "$MODEL")"
    ROOT="$RESULTS/$MACHINE_DIR"
    mkdir -p "$ROOT" || return 1
    printf '\nMac: %s | modelo: %s\n' "${SERIAL:-No disponible (se usa UUID)}" "$MODEL"
}
inventory() {
    printf 'Leyendo especificaciones de la Mac…\n'
    {
        printf 'ESPECIFICACIONES DEL EQUIPO\nFecha: %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
        printf 'Serie de la Mac: %s\nIdentificador de modelo: %s\nUUID: %s\n' "${SERIAL:-No disponible}" "$MODEL" "$HOST_TOKEN"
        printf 'Arquitectura: %s\nVersión de macOS: %s\n' "$(uname -m)" "$(sw_vers -productVersion)"
        printf 'RAM instalada (bytes): %s\nCPU / chip (si disponible): %s\n\n' "$(sysctl -n hw.memsize 2>/dev/null)" "$(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
        printf 'INFORMACIÓN DE APPLE: hardware, GPU/pantalla y batería\n'
        if ! system_profiler -detailLevel full SPHardwareDataType SPDisplaysDataType SPPowerDataType 2>/dev/null; then
            printf 'system_profiler no pudo completar la lectura; ver sensores originales.\n'
        fi
        printf '\nSENSORES ORIGINALES DE BATERÍA (serie, fabricante y capacidades si existen)\n'
        ioreg -r -c AppleSmartBattery -l -w 0 2>/dev/null
    } > "$RUN/Especificaciones.txt" || return 1
    cp "$RUN/Especificaciones.txt" "$ROOT/Especificaciones.txt.tmp.$$" &&
        mv -f "$ROOT/Especificaciones.txt.tmp.$$" "$ROOT/Especificaciones.txt"
}
active_lock() {
    [ -f "$LOCK/pid" ] && [ -f "$LOCK/firma" ] || return 1
    local p saved now
    p=$(cat "$LOCK/pid"); saved=$(cat "$LOCK/firma")
    case "$p" in ''|*[!0-9]*) return 1;; esac
    now=$(signature "$p")
    [ -n "$now" ] && [ "$now" = "$saved" ]
}
summary() {
    local dir="$1" state="$2"
    estimate_report "$dir" "$state" || printf 'No se pudo actualizar la estimación para %s.\n' "$dir"
    {
        printf 'INFORME DE PRUEBA DE BATERÍA\nEstado: %s\n\n' "$state"
        cat "$dir/configuracion.txt"
        printf '\nRESULTADOS OBSERVADOS\n'
        awk -F, -v complete="$(wc -l < "$dir/Mediciones.csv")" 'NR>complete+0 {next} NR==1 {next} NF==19 && $1 ~ /^[0-9]+$/ {
          if(n==0){first=$1; start=$2; pct=$4} n++; last=$1; finish=$2; endpct=$4
          cycles=$8; voltage=$6; rawmax=$12; design=$13
          if($9!=""){v=$9+0; if(!nt||v<tmin)tmin=v; if(!nt||v>tmax)tmax=v; nt++}
          if($10!=""){sum+=$10; np++}
        } END {
          if(!n){print "No hay muestras completas."; exit}
          seconds=last-first
          printf "Muestras completas: %d\nInicio observado: %s\nÚltima muestra: %s\n",n,start,finish
          printf "Duración observada: %02d:%02d:%02d (%d segundos)\n",seconds/3600,(seconds%3600)/60,seconds%60,seconds
          printf "Batería inicial/final: %s%% / %s%%\n",pct,endpct
          printf "Últimos ciclos / voltaje mV: %s / %s\n",cycles,voltage
          printf "Capacidad máxima raw / capacidad de diseño mAh: %s / %s\n",rawmax,design
          if(seconds>0 && pct!="" && endpct!="") printf "Descarga media: %.2f puntos porcentuales/hora\n",(pct-endpct)*3600/seconds
          if(nt) printf "Temperatura de batería observada: %.2f a %.2f °C\n",tmin,tmax
          if(np) printf "Potencia eléctrica media muestreada (con signo): %.2f W\n",sum/np
        }' "$dir/Mediciones.csv"
        printf '\nESTADO ESTIMADO\n'
        if [ -f "$dir/Estado_bateria.txt" ]; then cat "$dir/Estado_bateria.txt"; else printf 'Estimación no disponible.\n'; fi
        printf '\nINTERPRETACIÓN\n'
        printf '%s\n' 'La duración termina en la última muestra completa, NO en la hora exacta del apagado.'
        printf '%s\n' 'Una interrupción sin cierre puede ser apagado, suspensión, cierre de Terminal u otra causa.'
        printf '%s\n' 'Consultar eventos.txt y energia-recuperacion.txt para contrastar la causa.'
        printf '%s\n' 'Las celdas vacías son sensores no disponibles. Capacidad y temperatura dependen del modelo.'
        printf '%s\n' 'La carga elegida es demanda de CPU; no garantiza consumo fijo en vatios ni prueba de GPU.'
        printf '%s\n' 'Este informe describe esta prueba; no certifica por sí solo el estado de salud de la batería.'
        printf '\nARCHIVOS\nCSV: Mediciones.csv\nEspecificaciones: Especificaciones.txt\nJSON: Diagnostico_bateria.json\n'
    } > "$dir/Informe.txt.tmp.$$" && mv -f "$dir/Informe.txt.tmp.$$" "$dir/Informe.txt"
    json_report "$dir" "$state"
}
json_report() {
    local dir="$1" state="$2"
    awk -F, -v status="$state" -v complete="$(wc -l < "$dir/Mediciones.csv")" '
      function quote(s, out,i,c) {
        out="\""; for(i=1;i<=length(s);i++) {
          c=substr(s,i,1)
          if(c=="\"") out=out "\\\""; else if(c=="\\") out=out "\\\\"
          else if(c=="\t") out=out "\\t"; else if(c=="\r") out=out "\\r"
          else out=out c
        }; return out "\""
      }
      function number(s){return s ~ /^-?[0-9]+([.][0-9]+)?$/ ? s : "null"}
      FILENAME ~ /configuracion.txt$/ {
        if(index($0,"Serie de la Mac: ")==1) serial=substr($0,18)
        if(index($0,"Modelo: ")==1) model=substr($0,9)
        next
      }
      FNR>complete+0 {next}
      FNR==1 {next}
      NF==19 && $1 ~ /^[0-9]+$/ {
        if(n==0){first=$1; start=$2; pct=$4}; n++; last=$1; finish=$2; endpct=$4
        cycles=$8; volts=$6; amps=$7; temp=$9; watts=$10; rawmax=$12; design=$13
      }
      END {
        printf "{\n  \"version_formato\": 1,\n  \"serie_mac\": %s,\n  \"modelo\": %s,\n  \"estado\": %s,\n",quote(serial),quote(model),quote(status)
        printf "  \"inicio_observado\": %s,\n  \"ultima_muestra\": %s,\n  \"muestras\": %d,\n",quote(start),quote(finish),n
        printf "  \"duracion_observada_s\": %s,\n  \"bateria_inicial_pct\": %s,\n  \"bateria_final_pct\": %s,\n",(n?last-first:"null"),number(pct),number(endpct)
        printf "  \"ultimos_sensores\": {\"ciclos\": %s, \"voltaje_mV\": %s, \"corriente_mA\": %s, \"temperatura_bateria_C\": %s, \"potencia_W\": %s, \"capacidad_max_raw\": %s, \"capacidad_diseno_mAh\": %s},\n",number(cycles),number(volts),number(amps),number(temp),number(watts),number(rawmax),number(design)
        printf "  \"limite\": \"Duracion hasta la ultima muestra completa; hora y causa exactas del apagado no confirmadas\"\n}\n"
      }' "$dir/configuracion.txt" "$dir/Mediciones.csv" > "$dir/Diagnostico_bateria.json.tmp.$$" &&
        mv -f "$dir/Diagnostico_bateria.json.tmp.$$" "$dir/Diagnostico_bateria.json"
}
stop_children() {
    if [ -n "$LOAD_PID" ]; then kill -TERM "$LOAD_PID" 2>/dev/null; wait "$LOAD_PID" 2>/dev/null; LOAD_PID=""; fi
    if [ -n "$CAFFEINE_PID" ]; then kill "$CAFFEINE_PID" 2>/dev/null; wait "$CAFFEINE_PID" 2>/dev/null; CAFFEINE_PID=""; fi
}
cleanup() {
    stop_children
    if [ "$OWN_LOCK" = 1 ]; then rm -f "$LOCK/pid" "$LOCK/firma" "$LOCK/run"; rmdir "$LOCK" 2>/dev/null; fi
}
finish() {
    stop_children
    event "$1"
    summary "$RUN" "$1"
    atomic "$RUN/estado.txt" "$1"
    sync
    send_report "$RUN"
    printf '\n%s\nInforme: %s/Informe.txt\n' "$1" "$RUN"
}
interrupted() { if [ -n "$RUN" ]; then finish 'Detenida por el usuario o cierre de Terminal'; fi; exit 0; }

# El controlador y todos sus hijos se limpian también al desaparecer el proceso principal.
load_controller() (
    pids=""; parent="$1"; workers="$2"; on="$3"; off="$4"
    load_cleanup() {
        trap '' TERM INT HUP
        for p in $pids; do kill -CONT "$p" 2>/dev/null; kill -TERM "$p" 2>/dev/null; done
        wait 2>/dev/null
    }
    trap 'exit 0' TERM INT HUP
    trap load_cleanup EXIT
    i=0
    while [ "$i" -lt "$workers" ]; do
        /usr/bin/yes > /dev/null & pids="$pids $!"
        i=$((i+1))
    done
    while kill -0 "$parent" 2>/dev/null; do
        for p in $pids; do kill -CONT "$p" 2>/dev/null; done
        sleep "$on"
        if [ "$off" != 0 ]; then
            for p in $pids; do kill -STOP "$p" 2>/dev/null; done
            sleep "$off"
        fi
    done
)

# Campos IOKit opcionales: no se confunden capacidades porcentuales con mAh.
sample() {
    local now stamp power pct vals load thermal
    now=$(date +%s); stamp=$(date '+%Y-%m-%dT%H:%M:%S%z')
    power=$(pmset -g batt 2>/dev/null)
    pct=$(printf '%s\n' "$power" | sed -n 's/.*[[:space:]]\([0-9][0-9]*\)%.*/\1/p' | head -1)
    SOURCE=Unknown
    case "$power" in *"AC Power"*) SOURCE=AC;; *"Battery Power"*) SOURCE=Battery;; esac
    ioreg -r -c AppleSmartBattery -l -w 0 > "$RUN/.ioreg.tmp" 2>/dev/null
    vals=$(awk '
      function value(line, x){x=line; sub(/^.*= /,"",x); gsub(/[" ]/,"",x); return x}
      /^[[:space:]]*"[A-Za-z0-9]+" = / {
        key=$0; sub(/^[[:space:]]*"/,"",key); sub(/".*/,"",key); a[key]=value($0)
      }
      function num(k){return a[k] ~ /^-?[0-9]+$/ ? a[k] : ""}
      function signed(s, base,i,d,borrow,out) {
        if(length(s)!=20 || substr(s,1,4)!="1844") return s
        base="18446744073709551616"; borrow=0; out=""
        for(i=20;i>0;i--){d=substr(base,i,1)-substr(s,i,1)-borrow; borrow=(d<0); if(d<0)d+=10; out=d out}
        return -(out+0)
      }
      END {
        v=num("Voltage"); amp=num("Amperage"); temp=num("Temperature")
        if(amp!="") amp=signed(amp)
        if(amp!="" && (amp+0 < -200000 || amp+0 > 200000)) amp=""
        tc=""; if(temp!="" && temp+0>=0 && temp+0<=10000) tc=sprintf("%.2f",temp/100)
        watts=""; if(v!="" && amp!="") watts=sprintf("%.3f",v*amp/1000000)
        printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s",v,amp,num("CycleCount"),tc,watts,num("AppleRawCurrentCapacity"),num("AppleRawMaxCapacity"),num("DesignCapacity"),num("MaxCapacity"),a["ExternalConnected"],a["IsCharging"],num("PermanentFailureStatus")
      }' "$RUN/.ioreg.tmp")
    load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2}')
    thermal=$(pmset -g therm 2>/dev/null | awk -F' = ' '/CPU_Speed_Limit/ {gsub(/[^0-9]/,"",$2); print $2; exit}')
    printf '%s,%s,%s,%s,%s,%s,%s,%s\n' "$now" "$stamp" "$((now-START))" "$pct" "$SOURCE" "$vals" "$load" "$thermal" >> "$RUN/Mediciones.csv" || return 1
    mv -f "$RUN/.ioreg.tmp" "$RUN/bateria-ultima.txt"
    LAST_SAMPLE="$now"
    printf '\r%s | batería %s%% | fuente %s | transcurridos %ss     ' "$stamp" "${pct:-?}" "$SOURCE" "$((now-START))"
}

main() {
    if [ "$(uname -s)" != Darwin ]; then printf 'Este programa requiere macOS.\n'; return 1; fi
    [ ! -L "$RESULTS" ] || { printf 'Resultados no puede ser un enlace a otra carpeta.\n'; return 1; }
    if [ "${1:-}" = --permisos ]; then repair_with_admin; return $?; fi
    PLATFORM=$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null)
    HOST_TOKEN=$(printf '%s\n' "$PLATFORM" | awk -F'"' '/"IOPlatformUUID" = / {print $4; exit}')
    mkdir -p "$RESULTS" || { printf 'No se puede escribir en la carpeta del programa.\n'; return 1; }
    if ! repair_results_permissions; then
        printf 'Algunos permisos anteriores no se pudieron corregir. Usá Reparar permisos.command si no podés acceder a esos resultados.\n'
    fi
    local probe="$RESULTS/.escritura-$$"
    printf 'ok\n' > "$probe" && rm -f "$probe" || { printf 'La carpeta está en modo solo lectura o el disco está lleno.\n'; return 1; }
    case "${1:-}" in
      --stop)
        if active_lock && [ -f "$LOCK/run" ]; then
            local target; target=$(cat "$LOCK/run")
            case "$target" in "$RESULTS"/*/Prueba-*) touch "$target/DETENER"; printf 'Detención solicitada.\n';; *) return 1;; esac
        else printf 'No hay una prueba activa.\n'; fi
        return;;
      ''|--recuperar|--enviar) ;;
      *) printf 'Uso: %s [--stop | --recuperar | --enviar | --permisos]\n' "$0"; return 1;;
    esac
    if active_lock; then
        if [ "${1:-}" = --recuperar ] || [ "${1:-}" = --enviar ]; then
            printf 'La prueba sigue activa. Se abrirán los resultados guardados hasta ahora.\n'
            open "$RESULTS" 2>/dev/null
            return 0
        fi
        printf 'Ya hay una prueba activa. Escribí D para detenerla o Enter para salir: '
        read -r answer
        case "$answer" in d|D) "$BASH" "$0" --stop;; esac
        return
    fi
    # Solo se quitan archivos conocidos de un bloqueo anterior; nunca borrado recursivo.
    if [ -d "$LOCK" ]; then
        # Otra apertura puede estar escribiendo la firma: no reclamar un bloqueo recién creado.
        local lock_time age
        lock_time=$(stat -f '%m' "$LOCK" 2>/dev/null)
        case "$lock_time" in
          ''|*[!0-9]*) ;;
          *) age=$(( $(date +%s)-lock_time ));
             if [ "$age" -ge 0 ] && [ "$age" -lt 5 ]; then
                 printf 'Otra apertura está iniciando o acaba de interrumpirse. Esperá 5 segundos y volvé a abrir.\n'
                 return 1
             fi;;
        esac
        rm -f "$LOCK/pid" "$LOCK/firma" "$LOCK/run"; rmdir "$LOCK" 2>/dev/null
    fi
    mkdir "$LOCK" 2>/dev/null || { printf 'No se pudo tomar el bloqueo. Volvé a intentar.\n'; return 1; }
    OWN_LOCK=1
    printf '%s\n' "$$" > "$LOCK/pid"; signature "$$" > "$LOCK/firma"
    trap cleanup EXIT
    trap interrupted INT TERM HUP
    local dir state recovered=0
    for dir in "$RESULTS"/*/Prueba-*; do
        [ -d "$dir" ] && [ -f "$dir/estado.txt" ] || continue
        state=$(cat "$dir/estado.txt")
        if [ "$state" = en_curso ]; then
            state='Recuperada tras interrupción sin cierre; causa sin confirmar'
            if [ -f "$dir/host-uuid.txt" ] && [ "$(cat "$dir/host-uuid.txt")" = "$HOST_TOKEN" ] && [ -n "$HOST_TOKEN" ]; then
                pmset -g log 2>/dev/null | tail -n 1500 > "$dir/energia-recuperacion.txt"
            else
                printf 'Recuperada en otro equipo o sin UUID. No se atribuyen a esta prueba los eventos de la Mac actual.\n' > "$dir/energia-recuperacion.txt"
            fi
            summary "$dir" "$state"
            atomic "$dir/estado.txt" "$state"
            printf '\nPrueba recuperada: %s/Informe.txt\n' "$dir"
            recovered=1
        fi
        # Actualiza también informes de versiones previas; sin consentimiento no hay envío.
        if [ "$state" != en_curso ]; then summary "$dir" "$state"; fi
        send_report "$dir"
    done
    if [ "${1:-}" = --recuperar ] || [ "${1:-}" = --enviar ] || [ "$recovered" = 1 ]; then
        open "$RESULTS" 2>/dev/null
        printf '\nRecuperación terminada. Para otra prueba, abrí nuevamente el programa.\n'
        return
    fi
    identify || return 1
    printf '\nDIAGNÓSTICO DE BATERÍA — hasta suspensión/apagado crítico\n'
    printf 'Guardá tu trabajo. Usá una superficie ventilada y dejá la tapa abierta.\n'
    printf 'La pantalla permanecerá encendida y se evitará la suspensión por inactividad durante la prueba.\n'
    printf 'No se modifica la protección de batería de macOS. No requiere sudo.\n'
    printf 'Si conectás el cargador, la prueba terminará. S + Enter o Ctrl+C detienen.\n\n'
    printf 'Carga: 1) moderada, mitad de núcleos al 50%%; 2) máxima, todos los núcleos al 100%%.\nElegí [1/2, predeterminado 1]: '
    local choice workers on off profile cores answer
    read -r choice || return 1
    cores=$(sysctl -n hw.logicalcpu); case "$cores" in ''|*[!0-9]*|0) cores=2;; esac
    case "$choice" in
      1|'') workers=$(( (cores+1)/2 )); on=1; off=1; profile=moderada;;
      2) workers="$cores"; on=2; off=0; profile=maxima;;
      *) printf 'Opción inválida.\n'; return 1;;
    esac
    local initial
    initial=$(pmset -g batt 2>/dev/null)
    case "$initial" in *"Battery Power"*) ;; *) printf 'Desconectá el cargador y volvé a abrir el programa.\n'; return 1;; esac
    case "$initial" in *"InternalBattery"*) ;; *) printf 'No se detectó batería interna.\n'; return 1;; esac
    printf 'Escribí y minúscula + Enter para comenzar la descarga hasta el límite de macOS: '
    read -r answer || return 1
    [ "$answer" = y ] || { printf 'Prueba cancelada.\n'; return 0; }
    RUN="$ROOT/Prueba-$(date '+%Y-%m-%d_%H-%M-%S')-$$"
    mkdir "$RUN" || return 1
    printf '%s\n' "$RUN" > "$LOCK/run"
    printf '%s\n' "$HOST_TOKEN" > "$RUN/host-uuid.txt"
    inventory || { printf 'No se pudieron guardar las especificaciones. Se cancela la carga.\n'; RUN=""; return 1; }
    setup_consent || { printf 'No se pudo guardar la autorización de envío. Se cancela la carga.\n'; RUN=""; return 1; }
    START=$(date +%s); LAST_SAMPLE="$START"
    {
        printf 'Inicio: %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
        printf 'Serie de la Mac: %s\n' "${SERIAL:-No disponible}"
        printf 'Modelo: %s\nArquitectura: %s\nmacOS: %s\n' "$(sysctl -n hw.model)" "$(uname -m)" "$(sw_vers -productVersion)"
        printf 'Perfil: %s; procesos CPU: %s; ciclo activo/reposo: %s/%s segundos\nIntervalo objetivo: %ss\n' "$profile" "$workers" "$on" "$off" "$INTERVAL"
        printf 'Pantalla encendida y suspensión por inactividad bloqueada durante la prueba (caffeinate -di).\n'
        printf 'Brillo, red y otras aplicaciones: ajustes del usuario.\n'
    } > "$RUN/configuracion.txt"
    printf '%s\n' 'epoch_s,fecha_local,transcurrido_s,bateria_pct,fuente,voltaje_mV,corriente_mA,ciclos,temperatura_bateria_C,potencia_W,capacidad_actual_raw,capacidad_max_raw,capacidad_diseno_mAh,max_capacity_raw,cargador_conectado,cargando,fallo_permanente_raw,carga_sistema_1m,limite_velocidad_CPU_pct' > "$RUN/Mediciones.csv"
    atomic "$RUN/estado.txt" en_curso
    event 'Inicio; descarga hasta el límite crítico gestionado por macOS'
    ioreg -r -c AppleSmartBattery -l -w 0 > "$RUN/bateria-inicial.txt" 2>/dev/null
    pmset -g custom > "$RUN/energia-inicial.txt" 2>/dev/null
    sample || { finish 'Error al guardar telemetría'; return 1; }
    summary "$RUN" en_curso
    sync
    if [ "$SOURCE" != Battery ]; then finish 'Finalizada: fuente de energía no válida'; return; fi
    caffeinate -di -w "$$" >/dev/null 2>&1 & CAFFEINE_PID=$!
    load_controller "$$" "$workers" "$on" "$off" & LOAD_PID=$!
    printf '\nGuardando en %s\nS + Enter para detener.\n' "$RUN"
    local now key
    while :; do
        key=""
        if read -r -t "$INTERVAL" key; then
            case "$key" in s|S|stop|STOP) finish 'Detenida por el usuario'; break;; esac
        elif [ ! -t 0 ]; then
            finish 'Finalizada: entrada de Terminal cerrada'; break
        fi
        if [ -f "$RUN/DETENER" ]; then finish 'Detenida por el usuario'; break; fi
        now=$(date +%s)
        if [ "$now" -lt "$LAST_SAMPLE" ] || [ "$((now-LAST_SAMPLE))" -gt "$((INTERVAL+30))" ]; then
            pmset -g log 2>/dev/null | tail -n 1500 > "$RUN/energia-recuperacion.txt"
            finish 'Finalizada tras pausa prolongada, posible suspensión o cambio de reloj'; break
        fi
        if ! kill -0 "$LOAD_PID" 2>/dev/null; then finish 'Finalizada: el controlador de carga terminó'; break; fi
        sample || { finish 'Error al guardar telemetría'; return 1; }
        summary "$RUN" en_curso
        sync
        if [ "$SOURCE" != Battery ]; then finish 'Finalizada: cargador conectado o fuente desconocida'; break; fi
    done
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
