#!/bin/bash
DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1
/bin/bash "$DIR/Motor.sh" --recuperar
result=$?
printf "\nPresioná Enter para cerrar esta ventana… "
read -r ignored
exit "$result"
