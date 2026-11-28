# Motor de estimación 1.0. Sin dependencias; compatible con awk de macOS.
function q(s, o,i,c) {
    o="\""; for(i=1;i<=length(s);i++) {c=substr(s,i,1)
        if(c=="\"") o=o "\\\""; else if(c=="\\") o=o "\\\\"
        else if(c=="\t") o=o "\\t"; else if(c=="\r") o=o "\\r"; else o=o c
    }; return o "\""
}
function num(s) {return s ~ /^-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$/ ? sprintf("%.12g",s+0) : "null"}
function capvalid(s) {return s ~ /^[0-9]+$/ && s+0>100 && s+0<50000}
BEGIN {FS="\t"; source="unavailable"; verdict="unknown"; finish="unknown"; health=""}
FILENAME==references {
    if($0 !~ /^#/ && NF>=3 && model ~ $1) {limit=$2; family=$3}; next
}
FILENAME==config {
    if(index($0,"Perfil: ")==1) {profile=$0; sub(/^Perfil: /,"",profile); sub(/;.*/,"",profile)
        workers=$0; sub(/^.*procesos CPU: /,"",workers); sub(/;.*/,"",workers)}
    if(index($0,"Arquitectura: ")==1) arch=substr($0,15)
    if(index($0,"macOS: ")==1) os=substr($0,8)
    next
}
FILENAME==battery {
    if($0 ~ /^[[:space:]]*"[A-Za-z0-9]+" = /) {
        k=$0; sub(/^[[:space:]]*"/,"",k); sub(/".*/,"",k)
        v=$0; sub(/^.*= /,"",v); gsub(/[" ]/,"",v); b[k]=v
    }; next
}
FILENAME==spec {
    # El porcentaje explícito de macOS tiene prioridad sobre cocientes de capacidades.
    if($0 ~ /Maximum Capacity: [0-9]+%/) {p=$0; sub(/^.*Maximum Capacity: /,"",p); sub(/%.*/,"",p); if(p+0>0 && p+0<=120) reported=p+0}
    if($0 ~ /Condition: (Service Recommended|Replace Soon|Replace Now|Service Battery)/) service=1
    next
}
FILENAME==csv {
    if(FNR==1 || FNR>complete+0) next
    nfields=split($0,a,","); if(nfields!=19 || a[1] !~ /^[0-9]+$/) next
    if(!n) {first=a[1]+0; start=a[4]; firstraw=a[12]; firstdesign=a[13]; firstlegacy=a[14]}
    n++; last=a[1]+0; end=a[4]; cycles=a[8]
    if(a[9]!="") {t=a[9]+0; if(!nt||t>tmax)tmax=t; nt++}
    if((n-1)%stride==0 || FNR==complete) {
        if(ns) series=series ","
        series=series "[" (last-first) "," num(a[4]) "," num(a[6]) "," num(a[7]) "," num(a[9]) "," num(a[10]) "]"; ns++
    }
}
END {
    if(!capvalid(b["DesignCapacity"]) && capvalid(firstdesign)) b["DesignCapacity"]=firstdesign
    if(!capvalid(b["AppleRawMaxCapacity"]) && capvalid(firstraw)) b["AppleRawMaxCapacity"]=firstraw
    if(!capvalid(b["MaxCapacity"]) && capvalid(firstlegacy)) b["MaxCapacity"]=firstlegacy
    if(reported!="") {health=reported; source="macos_percentage"}
    else if(capvalid(b["DesignCapacity"]) && capvalid(b["AppleRawMaxCapacity"])) {health=100*b["AppleRawMaxCapacity"]/b["DesignCapacity"]; source="raw_capacity_ratio"}
    else if(capvalid(b["DesignCapacity"]) && capvalid(b["MaxCapacity"])) {health=100*b["MaxCapacity"]/b["DesignCapacity"]; source="legacy_capacity_ratio"}
    if(health!="" && (health+0<1 || health+0>120)) {health=""; source="unavailable"}
    if(health!="") verdict=(health+0<80?"capacity_reduced":"capacity_preserved")
    if(service) verdict="service_recommended"
    if(b["PermanentFailureStatus"] ~ /^[0-9]+$/ && b["PermanentFailureStatus"]+0>0) verdict="battery_fault"
    duration=(n?last-first:0); span=(start!="" && end!=""?start-end:0)
    if(status ~ /usuario|Terminal/) finish="manual"
    else if(status ~ /cargador|fuente/) finish="power_connected"
    else if(status ~ /pausa/) finish="pause"
    else if(status ~ /interrupción/) finish="interrupted"
    else if(status ~ /Error|Error|fall|controlador/) finish="error"
    quality=(span>=80 && duration>=600?"wide_span_end_unconfirmed":"partial")
    if(profile!="moderada" && profile!="maxima") profile="unknown"
    if(arch!="arm64" && arch!="x86_64") arch="unknown"
    if(os !~ /^[0-9]+[.][0-9]+([.][0-9]+)?$/) os="unknown"
    printf "ESTADO ESTIMADO DE LA BATERÍA — motor 1.0\nModelo: %s\n",model > text
    printf "Referencia del modelo: %s\n",(family!=""?family:"Modelo sin referencia verificada") > text
    printf "Capacidad estimada conservada: %s\n",(health!=""?sprintf("%.1f%%",health):"No disponible; datos insuficientes") > text
    printf "Método: %s\n",source > text
    label="Datos insuficientes"
    if(verdict=="capacity_preserved") label="Capacidad conservada respecto del umbral orientativo del 80%"
    if(verdict=="capacity_reduced") label="Capacidad reducida; evaluar servicio según síntomas y macOS"
    if(verdict=="service_recommended") label="macOS recomienda servicio"
    if(verdict=="battery_fault") label="El controlador informa un indicador de fallo; requiere revisión"
    printf "Conclusión orientativa: %s\n",label > text
    printf "Ciclos observados: %s\nCiclos de referencia para este modelo: %s\n",(cycles!=""?cycles:"No disponibles"),(limit!=""?limit:"No verificados") > text
    if(limit!="" && cycles!="") printf "Uso del límite de ciclos: %.1f%%; no equivale a salud restante.\n",100*cycles/limit > text
    if(limit!="" && cycles!="" && cycles+0>=limit+0) print "Se alcanzó el límite de ciclos de referencia; evaluar reemplazo." > text
    printf "Duración observada: %d segundos; descarga registrada: %.1f puntos.\n",duration,span > text
    if(nt) printf "Temperatura máxima de batería registrada: %.2f °C (no es temperatura de CPU).\n",tmax > text
    print "Comparación de autonomía con otras Mac iguales: todavía no hay una referencia validada." > text
    print "No se compara esta carga de CPU con las horas publicitadas de navegación/video." > text
    print "La capacidad es una estimación del controlador, no energía útil medida en laboratorio." > text
    print "Una interrupción no confirma agotamiento: duración hasta la última muestra completa." > text
    print "El 80% es una referencia orientativa; este resultado no certifica seguridad ni salud." > text
    print "Fuentes: https://support.apple.com/102888 https://support.apple.com/108376" > text
    close(text)
    printf "{\"engine_version\":\"1.0\",\"model\":%s,\"capacity_health_pct\":%s,\"health_source\":%s,\"assessment\":%s,\"cycles\":%s,\"cycle_limit\":%s,\"cohort_reference\":null}\n",q(model),num(health),q(source),q(verdict),num(cycles),num(limit) > json; close(json)
    if(report_id !~ /^[A-Za-z0-9-]+$/ || length(report_id)!=36) exit
    printf "{\"schema_version\":1,\"app_version\":\"0.3.0\",\"report_id\":%s,\"consent_version\":\"1\",\"model\":%s,\"architecture\":%s,\"os_version\":%s,\"profile\":%s,\"workers\":%s,\"interval_s\":10,\"duration_s\":%s,\"start_pct\":%s,\"end_pct\":%s,\"sample_count\":%d,\"capacity_health_pct\":%s,\"health_source\":%s,\"cycles\":%s,\"cycle_limit\":%s,\"assessment\":%s,\"finish_kind\":%s,\"quality\":%s,\"series\":[%s]}\n",q(report_id),q(model),q(arch),q(os),q(profile),num(workers),num(duration),num(start),num(end),n,num(health),q(source),num(cycles),num(limit),q(verdict),q(finish),q(quality),series > payload; close(payload)
}
