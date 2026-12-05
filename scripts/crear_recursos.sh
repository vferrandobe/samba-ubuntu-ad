#!/usr/bin/env bash
# =============================================================================
# crear_recursos.sh
#
# Crea recursos compartidos de Samba a partir de un fichero CSV.
#
# Los recursos NO se escriben en smb.conf, sino en /etc/samba/smb-shares.conf.
# Ese fichero se carga desde smb.conf con esta línea (al final del fichero):
#
#     include = /etc/samba/smb-shares.conf
#
# Así smb.conf solo tiene la configuración general ([global], la que deja
# realm join) y todos los recursos quedan juntos en un fichero aparte.
#
# Si el grupo de una línea no existe en Active Directory, el script lo crea
# en el controlador de dominio con adcli (paquete adcli), usando un ticket de
# Kerberos del administrador. La contraseña se pide una sola vez, y solo si
# hace falta crear algún grupo o añadir algún miembro.
#
# La quinta columna del CSV (opcional) indica los usuarios del dominio que
# tienen que ser miembros del grupo. El script añade los que falten con
# adcli add-member. Los usuarios tienen que existir ya en el AD: el script
# no crea usuarios.
#
# Uso:
#     sudo ./crear_recursos.sh recursos.csv
#
# Formato del CSV (la primera línea es la cabecera y se ignora):
#     nombre;grupo;permiso;descripcion;miembros
#
#   - nombre:      nombre del recurso y de su carpeta (minúsculas, números y _)
#   - grupo:       grupo del dominio ASIX, escrito SIN el prefijo ASIX\
#   - permiso:     rw (lectura y escritura) o ro (solo lectura)
#   - descripcion: texto que verán los clientes al listar los recursos
#   - miembros:    usuarios del dominio separados por comas, sin el prefijo
#                  ASIX\ (puede quedar vacío)
#
# Ejemplo:
#     informatica;profes_info;rw;Departamento de Informática;joseramon,maria
# =============================================================================

# -----------------------------------------------------------------------------
# Modo estricto de bash:
#   -e           termina el script si un comando falla
#   -u           termina si se usa una variable que no existe
#   -o pipefail  en una tubería (a | b), da error si falla cualquiera de los comandos
# -----------------------------------------------------------------------------
set -euo pipefail

# -----------------------------------------------------------------------------
# Configuración
# -----------------------------------------------------------------------------
CSV=${1:?Uso: $0 recursos.csv}          # 1.er parámetro; si falta, muestra el uso y sale
BASE=/srv/samba                         # carpeta donde se crean las carpetas compartidas
CONF=/etc/samba/smb.conf                # configuración principal (solo se lee)
SHARES=/etc/samba/smb-shares.conf       # fichero donde se escriben los recursos
DOM=ASIX                                # nombre NetBIOS del dominio (prefijo ASIX\)
LOG=/var/log/samba_recursos.log         # registro de lo que hace el script

# Datos para crear grupos en Active Directory
DOMINIO=asix.mz                         # dominio DNS
REALM=ASIX.MZ                           # reino Kerberos (el dominio en mayúsculas)
ADMIN=Administrador                     # cuenta con permiso para crear grupos (Windows en español)
OU="OU=Samba,DC=asix,DC=mz"             # unidad organizativa donde se crean (tiene que existir)

# Vale 1 si el script ha pedido él mismo el ticket de Kerberos,
# para borrarlo al terminar y no dejar credenciales de administrador abiertas.
TICKET_PROPIO=0

# Vale 1 si se ha añadido algún usuario a algún grupo, para avisar al final.
MIEMBROS_NUEVOS=0

# -----------------------------------------------------------------------------
# log: escribe un mensaje con fecha y hora en pantalla y en el fichero de log.
# tee -a muestra el texto y a la vez lo añade al final del fichero.
# -----------------------------------------------------------------------------
log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }

# -----------------------------------------------------------------------------
# Al salir del script (bien o con error) se ejecuta esta trampa: si el ticket
# de Kerberos lo pidió el script, se destruye con kdestroy.
# -----------------------------------------------------------------------------
trap 'if [[ $TICKET_PROPIO -eq 1 ]]; then kdestroy; log "Ticket de Kerberos destruido"; fi' EXIT

# -----------------------------------------------------------------------------
# asegurar_ticket
# Consigue un ticket de Kerberos del administrador, necesario para cambiar
# cosas en Active Directory (crear grupos, añadir miembros).
#   klist -s no muestra nada: solo indica si ya hay un ticket válido.
#   Si no lo hay, kinit pide la contraseña de Administrador por teclado.
# Solo se pide una vez: las siguientes llamadas encuentran el ticket ya creado.
# -----------------------------------------------------------------------------
asegurar_ticket() {
    klist -s && return 0
    log "Hay que modificar el AD: se piden las credenciales de $ADMIN@$REALM"
    kinit "$ADMIN@$REALM" || return 1
    TICKET_PROPIO=1
}

# -----------------------------------------------------------------------------
# crear_grupo GRUPO RECURSO
# Crea el grupo en Active Directory y espera a que Linux lo vea.
# Devuelve 0 si todo va bien y 1 si algo falla.
# -----------------------------------------------------------------------------
crear_grupo() {
    local grupo=$1 recurso=$2

    asegurar_ticket || return 1

    # Crear el grupo en el DC.
    #    -C               usa el ticket de Kerberos (no pide contraseña)
    #    --domain-ou      unidad organizativa donde se crea el grupo
    #    --description    descripción que se verá en Usuarios y equipos de AD
    #    Active Directory crea por defecto grupos globales de seguridad,
    #    que son los que sirven para dar permisos.
    adcli create-group "$grupo" --domain="$DOMINIO" --domain-ou="$OU" \
        --description="Acceso al recurso $recurso" -C || return 1
    log "Grupo $DOM\\$grupo creado en el AD ($OU)"

    # Winbind recuerda que el grupo «no existía» (caché negativa).
    # Se vacía la caché y se espera hasta 10 s a que getent lo encuentre.
    net cache flush
    for _ in 1 2 3 4 5; do
        getent group "$DOM\\$grupo" >/dev/null && return 0
        sleep 2
    done
    return 1
}

# -----------------------------------------------------------------------------
# es_miembro GRUPO USUARIO
# Devuelve 0 si el usuario ya aparece como miembro del grupo.
#   getent group devuelve  ASIX\grupo:x:GID:ASIX\usuario1,ASIX\usuario2
#   cut -d: -f4      se queda con el cuarto campo: la lista de miembros
#   tr ',' '\n'      pone un miembro por línea
#   sed              quita el prefijo ASIX\ de cada nombre
#   grep -ixF        busca la línea que sea exactamente el usuario
#                    (-i sin distinguir mayúsculas, -x línea completa, -F texto literal)
# -----------------------------------------------------------------------------
es_miembro() {
    getent group "$DOM\\$1" | cut -d: -f4 | tr ',' '\n' | sed 's/^.*\\//' \
        | grep -ixF "$2" >/dev/null
}

# -----------------------------------------------------------------------------
# anadir_miembros GRUPO LISTA
# Añade al grupo los usuarios de LISTA (separados por comas) que todavía no
# sean miembros. Un fallo con un usuario no detiene el script: se registra
# y se sigue con el siguiente.
# -----------------------------------------------------------------------------
anadir_miembros() {
    local grupo=$1 lista=$2 usuario

    # ${lista//,/ } cambia las comas por espacios; el for recorre cada nombre.
    for usuario in ${lista//,/ }; do

        # El usuario tiene que existir en el dominio.
        if ! getent passwd "$DOM\\$usuario" >/dev/null; then
            log "ERROR: el usuario $DOM\\$usuario no existe; no se añade a $grupo"
            continue
        fi

        # Si ya es miembro, no hay nada que hacer.
        es_miembro "$grupo" "$usuario" && continue

        # Añadirlo en el DC con el ticket de Kerberos.
        asegurar_ticket || return 1
        if adcli add-member "$grupo" "$usuario" --domain="$DOMINIO" -C; then
            log "Usuario $DOM\\$usuario añadido al grupo $grupo"
            MIEMBROS_NUEVOS=1
        else
            log "AVISO: no se ha podido añadir $usuario a $grupo (¿ya era miembro?)"
        fi
    done
}

# -----------------------------------------------------------------------------
# Comprobaciones previas
# -----------------------------------------------------------------------------
# Hay que ser root para crear carpetas en /srv, cambiar ACL y editar /etc/samba.
[[ $EUID -eq 0 ]] || { echo "Ejecutar como root (sudo)"; exit 1; }

# El fichero CSV tiene que existir y poder leerse.
[[ -r $CSV ]] || { echo "No puedo leer $CSV"; exit 1; }

# Herramientas necesarias para crear grupos en el AD.
for cmd in adcli kinit klist; do
    command -v "$cmd" >/dev/null || { echo "Falta $cmd: sudo apt install adcli krb5-user"; exit 1; }
done

# smb.conf tiene que incluir smb-shares.conf; si no, los recursos que escribamos
# no se cargarían nunca. grep -E acepta espacios variables alrededor del "=".
if ! grep -Eq "^[[:space:]]*include[[:space:]]*=[[:space:]]*$SHARES[[:space:]]*$" "$CONF"; then
    echo "ERROR: $CONF no tiene la línea:  include = $SHARES"
    echo "Añádela al final de $CONF y vuelve a ejecutar el script."
    exit 1
fi

# Si smb-shares.conf todavía no existe, se crea vacío con un comentario.
if [[ ! -f $SHARES ]]; then
    echo "# Recursos compartidos (generado por crear_recursos.sh)" > "$SHARES"
    log "Creado $SHARES"
fi

# -----------------------------------------------------------------------------
# Copia de seguridad de smb-shares.conf antes de tocarlo.
# El nombre lleva la fecha y la hora para no machacar copias anteriores.
# Si al final testparm detecta un error, se restaura esta copia.
# -----------------------------------------------------------------------------
BACKUP="$SHARES.$(date +%Y%m%d%H%M%S).bak"
cp "$SHARES" "$BACKUP"
log "Copia de seguridad: $BACKUP"

# -----------------------------------------------------------------------------
# Bucle principal: una vuelta por cada línea del CSV.
#   tail -n +2   empieza en la línea 2, es decir, se salta la cabecera
#   IFS=';'      usa el punto y coma como separador de campos
#   read -r      lee los 5 campos en las 5 variables (-r: no interpreta las \)
#
# El CSV se lee por el descriptor 3 (read -u 3 y 3< al final del bucle), no
# por la entrada estándar. Así el teclado sigue libre para que kinit pueda
# pedir la contraseña. Y como no hay tubería (|), el bucle se ejecuta en el
# propio script y la variable TICKET_PROPIO conserva su valor al salir.
# -----------------------------------------------------------------------------
while IFS=';' read -r -u 3 NOMBRE GRUPO PERM DESC MIEMBROS; do

    # Si el CSV se guardó desde Excel o Windows, cada línea termina en \r\n.
    # Se quita el \r que queda al final del último campo (miembros, o
    # descripción si la línea solo tiene cuatro campos).
    DESC=${DESC%$'\r'}
    MIEMBROS=${MIEMBROS%$'\r'}

    # Las líneas vacías se ignoran.
    [[ -z $NOMBRE ]] && continue

    # Nombre completo del grupo tal como lo ve Linux a través de winbind: ASIX\grupo
    # (dentro de comillas dobles, \\ se convierte en una sola barra invertida).
    G="$DOM\\$GRUPO"

    # --- Validaciones de la línea. Si algo falla, se registra y se pasa a la siguiente ---

    # El nombre solo puede tener minúsculas, números y guion bajo.
    if ! [[ $NOMBRE =~ ^[a-z0-9_]+$ ]]; then
        log "ERROR $NOMBRE: nombre no válido (solo a-z, 0-9 y _)"; continue
    fi

    # El permiso solo puede ser rw o ro.
    if ! [[ $PERM == rw || $PERM == ro ]]; then
        log "ERROR $NOMBRE: permiso '$PERM' no válido (rw o ro)"; continue
    fi

    # El grupo tiene que existir en el dominio. getent pregunta al sistema,
    # que gracias a winbind en nsswitch.conf también ve los grupos del AD.
    # Si no existe, se crea en el DC con la función crear_grupo.
    if ! getent group "$G" >/dev/null; then
        log "El grupo $G no existe en el dominio: se crea"
        if ! crear_grupo "$GRUPO" "$NOMBRE"; then
            log "ERROR $NOMBRE: no se ha podido crear el grupo $G"; continue
        fi
    fi

    # --- Miembros del grupo (quinta columna del CSV) ---
    # Se hace antes de comprobar si el recurso existe: así, si se vuelve a
    # ejecutar el script con usuarios nuevos en el CSV, se añaden al grupo
    # aunque el recurso ya esté creado.
    anadir_miembros "$GRUPO" "$MIEMBROS"

    # El recurso no puede existir ya, ni en smb.conf ni en smb-shares.conf.
    # Así el script se puede ejecutar varias veces sin duplicar recursos.
    if grep -q "^\[$NOMBRE\]" "$CONF" "$SHARES"; then
        log "AVISO $NOMBRE: el recurso ya existe, no se vuelve a crear"; continue
    fi

    # --- Carpeta y permisos en Linux ---
    RUTA="$BASE/$NOMBRE"
    mkdir -p "$RUTA"                    # -p: crea también /srv/samba si no existe

    # Permisos básicos: el resto de usuarios puede entrar y leer (r-x).
    # IMPORTANTE: el chmod va ANTES que setfacl. En una carpeta con ACL, chmod
    # cambia la máscara; si se hiciera después, la máscara quedaría en r-x y
    # el grupo perdería la escritura aunque su ACL dijera rwx.
    chmod 755 "$RUTA"

    # Permiso del grupo según el CSV: rw -> rwx (leer, escribir, entrar)
    #                                 ro -> rx  (leer y entrar)
    [[ $PERM == rw ]] && P=rwx || P=rx

    # ACL para el grupo del dominio:
    #   -m     añade o modifica la entrada del grupo en la carpeta
    #   -d -m  la ACL por defecto: la heredan los ficheros y carpetas que se creen dentro
    #   -R     recursivo, por si la carpeta ya tenía contenido
    setfacl -R -m g:"$G":$P "$RUTA"
    setfacl -R -d -m g:"$G":$P "$RUTA"

    # --- Bloque del recurso en smb-shares.conf ---
    # cat >> ... <<EOF añade al final del fichero todo lo que hay hasta la línea EOF,
    # sustituyendo las variables ($NOMBRE, $RUTA...) por su valor.
    #   valid users  solo los miembros del grupo pueden conectarse al recurso
    #   read only    rw -> no (pueden escribir) · ro -> yes (solo lectura)
    cat >> "$SHARES" <<EOF

[$NOMBRE]
   comment = $DESC
   path = $RUTA
   browseable = yes
   valid users = @"$G"
   read only = $([[ $PERM == rw ]] && echo no || echo yes)
EOF

    log "OK $NOMBRE -> $G ($PERM)"
done 3< <(tail -n +2 "$CSV")

# -----------------------------------------------------------------------------
# Si se ha añadido algún usuario a algún grupo:
#   - se vacía la caché de winbind para que vea los cambios;
#   - se avisa de que el grupo no tiene efecto hasta que el usuario vuelve a
#     iniciar sesión (Linux y Samba calculan los grupos al iniciar la sesión).
# -----------------------------------------------------------------------------
if [[ $MIEMBROS_NUEVOS -eq 1 ]]; then
    net cache flush
    log "AVISO: los usuarios añadidos a un grupo tienen que volver a iniciar sesión (o reconectar el recurso) para que el cambio tenga efecto"
fi

# -----------------------------------------------------------------------------
# Validar y aplicar.
# testparm lee smb.conf y, a través del include, también smb-shares.conf.
#   - Si todo es correcto, se recarga la configuración con smbcontrol. Samba
#     aplica los cambios sin cortar las conexiones abiertas.
#   - Si hay un error, se restaura la copia de seguridad y el script termina con error.
# -----------------------------------------------------------------------------
if testparm -s "$CONF" >/dev/null 2>&1; then
    smbcontrol all reload-config
    log "Configuración correcta; Samba recargado"
else
    cp "$BACKUP" "$SHARES"
    log "ERROR: testparm ha fallado; se ha restaurado $BACKUP"
    exit 1
fi
