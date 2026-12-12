<p align="center">
  <img src="img/generalitat.gif" alt="Generalitat Valenciana" height="45">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="img/union-europea.png" alt="Unión Europea. Fondo Social Europeo" height="45">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="img/ies-marcos-zaragoza.png" alt="IES Marcos Zaragoza" height="45">
</p>

# Samba en Ubuntu Server 26.04

**Recursos compartidos, Active Directory y automatización con bash**

Administración de Sistemas Operativos · 2º Administración de Sistemas Informáticos en Red
IES Marcos Zaragoza

*José Ramón Soria Nieto*

---

## Índice

1. [Qué vamos a hacer](#1-qué-vamos-a-hacer)
2. [Introducción a Samba](#2-introducción-a-samba)
3. [El fichero smb.conf](#3-el-fichero-smbconf)
4. [Escenario de laboratorio](#4-escenario-de-laboratorio)
5. [Parte 1. Samba con usuarios y grupos locales](#5-parte-1-samba-con-usuarios-y-grupos-locales)
6. [Parte 2. Usuarios y grupos del dominio](#6-parte-2-usuarios-y-grupos-del-dominio)
7. [Parte 3. Automatización con bash y CSV](#7-parte-3-automatización-con-bash-y-csv)
8. [Problemas habituales](#8-problemas-habituales)
9. [Tres capas deciden el acceso](#9-tres-capas-deciden-el-acceso)
10. [Referencias](#10-referencias)

---

## 1. Qué vamos a hacer

La práctica tiene tres partes y las tres se hacen sobre la misma máquina Ubuntu Server:

| Parte | Qué se hace |
| --- | --- |
| **1. Samba independiente** | Ubuntu Server comparte la carpeta `/srv/samba/intercambio` con usuarios y grupos locales del propio servidor. |
| **2. Active Directory** | Ubuntu se une al dominio `asix.mz` y el acceso se controla con usuarios y grupos creados en el controlador de dominio. |
| **3. Automatización** | Un script bash lee un fichero CSV y crea las carpetas, los permisos, los grupos y los recursos de Samba. |

Los comandos están adaptados a **Ubuntu Server 26.04.1 LTS**. Los cambios de esta versión que afectan a la práctica son:

- `sudo` muestra asteriscos al escribir la contraseña (ahora es sudo-rs).
- El servicio de hora es **Chrony**, no systemd-timesyncd.
- Samba es la versión **4.23** y SMB1 viene desactivado.
- El fichero de netplan que crea el instalador ya no se llama `00-installer-config.yaml`.

---

## 2. Introducción a Samba

En una red se comparten recursos de varios tipos:

- **Almacenamiento:** directorios y archivos remotos, con NFS y Samba.
- **Impresión y captura:** impresoras, escáneres o plotters, con CUPS.
- **Software** (programas, bases de datos) y otros dispositivos.

**Samba** es un conjunto de utilidades para manejar el protocolo **SMB** (*Server Message Block*), después llamado **CIFS** (*Common Internet File System*), original de Microsoft. Su función es compartir archivos e impresoras.

- Tiene arquitectura **cliente/servidor**.
- Puede actuar como **controlador de dominio** Windows, para integrar servidores Linux con clientes de escritorio Windows.
- Actualmente está en su **versión 4**. Sitio oficial: <https://www.samba.org/>

### Componentes que se usan en la práctica

| Componente | Para qué sirve |
| --- | --- |
| `smbd` | Comparte ficheros e impresoras. Puertos TCP 445 y 139. |
| `nmbd` | Nombres NetBIOS y exploración de la red. Puertos UDP 137 y 138. |
| `winbindd` | Trae a Linux los usuarios y grupos del dominio. |
| `smbclient` | Cliente en modo texto para probar los recursos. |
| `smbpasswd` | Registra las cuentas en la base de datos de Samba. |
| `testparm` | Comprueba la sintaxis de `smb.conf`. |

---

## 3. El fichero smb.conf

Toda la configuración está en `/etc/samba/smb.conf`. El fichero se divide en **secciones**, cada una con su nombre entre corchetes:

| Sección | Contenido |
| --- | --- |
| `[global]` | Configuración del servidor. |
| `[homes]` | Permite acceder a las carpetas personales de los usuarios. En Ubuntu viene comentada. |
| `[printers]` | Configuración de las impresoras compartidas. |
| Otras secciones | Cualquier directorio del servidor se puede compartir con una sección propia y sus parámetros. |

```ini
[global]
   workgroup = SMR
   server string = %h server (Samba)
   security = user

[printers]
   path = /var/spool/samba
   printable = yes

[intercambio]
   comment = Recursos compartidos
   path = /hsrv/samba/intercambio
   browsable = yes
   writable = yes
```

Dentro de cada sección las opciones se escriben como `opción = valor`. Las líneas que empiezan por `#` o `;` son comentarios.

### 3.1. La sección [global]

| Qué configura | Opción | Ejemplo |
| --- | --- | --- |
| Puerto e IP de escucha | `interfaces`, `smb ports` | `interfaces = 192.168.100.10/24` |
| Método de autenticación | `security` | `user` (el servidor) o `ads` (Active Directory) |
| Grupo de trabajo o dominio | `workgroup` | `SMR`, `ASIX` |
| Archivo de logs | `log file` | `/var/log/samba/log.%m` |
| Nombre del servidor | `netbios name`, `server string` | `%h server (Samba)` |
| Papel del servidor | `server role` | `standalone server` |
| Cargar otro fichero | `include` | `/etc/samba/smb-shares.conf` |

`%h` se sustituye por el nombre del equipo y `%m` por el nombre del cliente. Por eso cada cliente tiene su propio fichero de log.

### 3.2. Opciones de un recurso compartido

```ini
[intercambio]
   comment = Recursos compartidos
   path = /srv/samba/intercambio
   browsable = yes
   writable = yes
```

- `path`: la ruta que se comparte.
- `browsable = yes`: el recurso se ve desde el entorno de red.
- `writable = yes`: el recurso tiene permiso de escritura en Samba. Equivale a `read only = no`.

### 3.3. Control de acceso

En la sección de cada recurso se define qué usuarios o grupos pueden acceder y qué pueden hacer. Los grupos se escriben con `@` delante.

| Opción | Significado | Ejemplo |
| --- | --- | --- |
| `valid users` / `invalid users` | Usuarios o grupos con acceso o sin él. Por defecto entran todos. `invalid` prevalece sobre `valid`. | `valid users = @alumnos joseramon` |
| `read only` | `yes`: solo lectura. `no`: se pueden crear ficheros y carpetas. | `read only = yes` |
| `writable` | Lo contrario de `read only`. | `writable = yes` |
| `read list` | Usuarios que solo leen, aunque el recurso sea modificable. | `read list = @alumnos` |
| `write list` | Usuarios que leen y escriben, aunque el recurso sea de solo lectura. | `write list = @alumnos joseramon` |
| `browsable` | `yes`: el recurso se ve desde el entorno de red. | `browsable = no` |
| `admin users` | Usuarios que operan sobre los ficheros como si fueran root. | `admin users = joseramon` |
| `guest only` | `yes`: solo se accede como invitado. | `guest only = yes` |
| `max connections` | Máximo de conexiones al recurso. `0` es ilimitado. | `max connections = 1000` |

Si no se indica `writable` ni `read only`, cualquier usuario registrado en Samba accede en modo lectura.

### 3.4. Dos capas de permisos

Los permisos de Samba **se superponen** a los del sistema de ficheros de Linux (`rwx` y ACL). Siempre gana el más restrictivo:

- Un directorio sin permiso de ejecución (`x`) no es accesible por la red aunque Samba lo permita.
- Un recurso sin escritura en Samba no se puede escribir aunque Linux lo permita.
- Un fichero sin permiso `w` no se puede modificar por la red aunque el recurso sea modificable.

Ejemplos de configuración (en todos, siempre que los permisos de Linux lo permitan):

```ini
# Todos los usuarios registrados, solo lectura
[compartido]
   path = /srv/samba/compartido
   read only = yes

# Lectura para todos; escritura solo para el grupo
[compartido]
   path = /srv/samba/compartido
   read only = yes
   write list = @grupo1

# Escritura para todos menos usuario1, que solo lee
[compartido]
   path = /srv/samba/compartido
   writable = yes
   read list = usuario1

# Solo entran usuario1 (lectura) y usuario2 (lectura y escritura)
[compartido]
   path = /srv/samba/compartido
   valid users = usuario1 usuario2
   read list = usuario1
   write list = usuario2
```

---

## 4. Escenario de laboratorio

```mermaid
flowchart TB
    internet(["Internet"]) --- router["Router de casa"]
    router --- casa

    subgraph casa["Red de casa · 192.168.0.0/24 (adaptador puente)"]
        mac["Mac anfitrión con VirtualBox<br/>192.168.0.64 · cliente SMB"]
        nic1["ubuntuserver · enp0s3<br/>192.168.0.68"]
    end

    subgraph interna["Red interna intnet · 192.168.100.0/24 (IP fijas, sin DHCP)"]
        nic2["ubuntuserver · enp0s8<br/>192.168.100.10"]
        dc["DC01 · Windows Server 2022<br/>192.168.100.2<br/>Dominio asix.mz · DNS · hora"]
        cli["Cliente Windows (opcional)<br/>192.168.100.20"]
    end

    mac -- "SMB 445" --> nic1
    nic1 === nic2
    nic2 <-- "Kerberos · LDAP" --> dc
    cli <--> nic2
```

Ubuntu tiene dos tarjetas de red: una en adaptador puente, por la que sale a Internet y por la que accede el equipo anfitrión, y otra en la red interna, por la que habla con el controlador de dominio.

| Máquina | Sistema | Red en VirtualBox | IP | Papel |
| --- | --- | --- | --- | --- |
| ubuntuserver · `enp0s3` | Ubuntu Server 26.04.1 | Adaptador puente | 192.168.0.68 (DHCP) | Acceso desde el anfitrión e Internet |
| ubuntuserver · `enp0s8` | | Red interna `intnet` | 192.168.100.10 | Comunicación con el dominio |
| DC01 | Windows Server 2022 | Red interna `intnet` | 192.168.100.2 | Controlador de `asix.mz` y DNS |
| Cliente (opcional) | Windows 10/11 | Red interna `intnet` | 192.168.100.20 | Pruebas como equipo del dominio |
| Equipo anfitrión | macOS + VirtualBox | Red de casa | 192.168.0.64 | Cliente SMB fuera del dominio |

- Dominio `asix.mz`, nombre NetBIOS `ASIX`.
- En un Windows Server en español, la cuenta de administrador se llama **`Administrador`**.
- Conviene hacer una **instantánea** de las máquinas virtuales antes de cada parte.

> Las direcciones de la red de casa son las del montaje de ejemplo. Cada uno tendrá las de su red.

---

## 5. Parte 1. Samba con usuarios y grupos locales

El servidor comparte `/srv/samba/intercambio` y gestiona sus propias cuentas.

### 5.1. Instalar Samba y preparar el sistema

```bash
sudo apt update && sudo apt full-upgrade -y
sudo timedatectl set-timezone Europe/Madrid     # Ubuntu Server viene en UTC

sudo apt install -y samba smbclient acl
systemctl status smbd nmbd                      # los dos, "active (running)"
smbd --version
```

`smbclient` sirve para probar los recursos y `acl` trae `setfacl` y `getfacl`.

**Configuración inicial.** En Debian se hace con `dpkg-reconfigure samba samba-common`, que pregunta el grupo de trabajo (por ejemplo, `SMR`) y si se usa la configuración WINS de DHCP (hay que contestar que no). En Ubuntu es más seguro editar el fichero a mano:

```bash
sudo cp /etc/samba/smb.conf /etc/samba/smb.conf.orig   # copia de seguridad
sudo nano /etc/samba/smb.conf
```

```ini
[global]
   workgroup = SMR
```
include = /etc/samba/recursos.conf

Después de cada cambio se comprueba la sintaxis y se reinician los servicios:

```bash
testparm
sudo systemctl restart smbd nmbd
```

### 5.2. Gestión de cuentas

Un usuario de Samba necesita dos cosas, cada una con su propia contraseña:

1. Una cuenta en el sistema (`adduser`).
2. Estar registrado en la base de datos de Samba (`smbpasswd`).

```bash
sudo adduser joseramon
sudo smbpasswd -a joseramon     # alta en Samba

sudo smbpasswd -d joseramon     # deshabilitar
sudo smbpasswd -e joseramon     # habilitar
sudo smbpasswd -x joseramon     # eliminar de Samba
sudo pdbedit -L                 # listar los usuarios de Samba
```

### 5.3. Ejemplo: el recurso [intercambio]

Requisitos:

- El directorio compartido es `/srv/samba/intercambio` y se ve desde el entorno de red.
- Los usuarios del grupo `intercambio` pueden escribir.
- El resto de usuarios solo puede leer.
- El usuario `joseramon` pertenece al grupo `intercambio`.

**1. Crear el directorio.** Se deja lectura y entrada para los demás (`755`), porque el resto de usuarios tiene que poder leer:

```bash
sudo mkdir -p /srv/samba/intercambio
sudo chmod 755 /srv/samba/intercambio
```

**2. Crear el grupo y darle permisos con ACL.** La ACL por defecto (`-d`) hace que lo que se cree dentro herede el permiso:

```bash
sudo groupadd intercambio
sudo setfacl -R -m g:intercambio:rwx /srv/samba/intercambio
sudo setfacl -R -d -m g:intercambio:rwx /srv/samba/intercambio
getfacl srv/samba/intercambio            # tiene que salir mask::rwx
```

> **El orden importa:** primero `chmod` y después `setfacl`. En una carpeta con ACL, `chmod` cambia la máscara. Si se hace después, la máscara queda en `r-x` y el grupo pierde la escritura aunque su ACL diga `rwx`.

**3. Añadir el usuario al grupo y registrarlo en Samba:**

```bash
sudo usermod -aG intercambio joseramon
sudo smbpasswd -a joseramon
```

> `usermod -aG` añade el grupo sin quitar los demás. Con `-G` a secas se reemplazan todos los grupos secundarios del usuario.

**4. Añadir el recurso a `smb.conf`.** Solo lectura para todos, salvo para el grupo:

```ini
[intercambio]
   comment = Recurso para el intercambio entre usuarios
   path = /srv/samba/intercambio
   browsable = yes
   read only = yes
   write list = @intercambio
```

**5. Comprobar y reiniciar:**

```bash
testparm
sudo systemctl restart smbd nmbd
```

### 5.4. Comprobar el acceso

```bash
smbclient -L //localhost -U joseramon              # lista los recursos
smbclient //localhost/intercambio -U joseramon     # entra en el recurso
```

Dentro de `smbclient`, `help` muestra los comandos disponibles (`ls`, `put`, `get`…).

| Cliente | Cómo se conecta |
| --- | --- |
| Linux | `smbclient //IP/intercambio -U usuario` |
| Windows | `\\IP\intercambio` en el Explorador |
| macOS | Finder → Ir → Conectarse al servidor → `smb://IP/intercambio` |

| Usuario | Leer | Escribir |
| --- | :---: | :---: |
| `joseramon` (grupo `intercambio`) | Sí | Sí |
| Otro usuario de Samba | Sí | No |

El usuario y la contraseña son los de `smbpasswd`, no los de la cuenta de Linux.

---

## 6. Parte 2. Usuarios y grupos del dominio

El servidor se une a `asix.mz` y los permisos se gestionan desde Active Directory.

### 6.1. Preparar Ubuntu para el dominio

Antes de unir el equipo hay que resolver cuatro cosas.

**1. Red interna con netplan.** Se crea un fichero propio para la tarjeta de la red interna, con el controlador como DNS:

```bash
ip a                                         # nombres de las interfaces
sudo nano /etc/netplan/60-red-interna.yaml
```

```yaml
network:
  version: 2
  ethernets:
    enp0s8:
      dhcp4: false
      addresses:
        - 192.168.100.10/24
      nameservers:
        addresses: [192.168.100.2]
        search: [asix.mz]
```

```bash
sudo chmod 600 /etc/netplan/60-red-interna.yaml
sudo netplan try
resolvectl query _ldap._tcp.asix.mz --type=SRV    # debe devolver el controlador
```

**2. Nombre del equipo.** En `hostnamectl` se pone solo el nombre corto; el dominio lo añade `/etc/hosts`:

```bash
sudo hostnamectl hostname ubuntuserver
sudo nano /etc/hosts
```

```text
127.0.0.1       localhost
192.168.100.10  ubuntuserver.asix.mz  ubuntuserver
```

```bash
hostname        # ubuntuserver
hostname -f     # ubuntuserver.asix.mz
```

**3. Hora sincronizada con el controlador.** Kerberos falla si hay más de 5 minutos de diferencia:

```bash
echo "server 192.168.100.2 iburst prefer" | sudo tee /etc/chrony/sources.d/dc.sources
sudo chronyc reload sources
chronyc sources -v            # el controlador aparece marcado con ^*
```

**4. Zona horaria.** NTP sincroniza en UTC; la zona solo cambia cómo se ve la hora:

```bash
sudo timedatectl set-timezone Europe/Madrid
```

### 6.2. Crear el grupo y el usuario en el controlador de dominio

En el DC, en *Usuarios y equipos de Active Directory* (`dsa.msc`):

1. Crear la unidad organizativa `Samba` (opcional), para tener juntos los objetos de la práctica.
2. *Nuevo → Grupo*: nombre `intercambio`, ámbito **Global**, tipo **Seguridad**.
3. *Nuevo → Usuario*: `joseramon`. Hay que **desmarcar** «El usuario debe cambiar la contraseña en el siguiente inicio de sesión».
4. En el grupo, pestaña *Miembros → Agregar*: `joseramon`.

Lo mismo con PowerShell:

```powershell
New-ADOrganizationalUnit -Name "Samba" -Path "DC=asix,DC=mz"

New-ADGroup -Name "intercambio" -GroupScope Global -GroupCategory Security `
    -Path "OU=Samba,DC=asix,DC=mz"

New-ADUser -Name "José Ramón" -SamAccountName "joseramon" `
    -UserPrincipalName "joseramon@asix.mz" -Path "OU=Samba,DC=asix,DC=mz" `
    -AccountPassword (Read-Host -AsSecureString "Contraseña") -Enabled $true

Add-ADGroupMember -Identity "intercambio" -Members "joseramon"
Get-ADGroupMember intercambio
```

### 6.3. Unir Ubuntu al dominio

```bash
sudo apt install realmd winbind libnss-winbind libpam-winbind samba-common-bin krb5-user

sudo realm discover asix.mz
sudo realm join -v --membership-software=samba --client-software=winbind -U Administrador asix.mz
realm list                       # configured: kerberos-member
```

`realm join` reescribe la sección `[global]` de `smb.conf` para el modo dominio (`security = ads`, `realm = ASIX.MZ` y las líneas `idmap`). Los recursos de la parte 1 siguen en el fichero.

Para que el sistema reconozca los usuarios y grupos del dominio, se añade `winbind` en `/etc/nsswitch.conf`:

```text
passwd:   files systemd winbind
group:    files systemd winbind
```

Comprobaciones:

```bash
sudo systemctl restart winbind smbd nmbd
sudo wbinfo -t                   # checking the trust secret ... succeeded
wbinfo -u                        # usuarios del dominio
wbinfo -g                        # grupos del dominio
id 'ASIX\joseramon'              # entre sus grupos, ASIX\intercambio
```

En el controlador, el equipo `UBUNTUSERVER` aparece en *Usuarios y equipos de Active Directory → Computers*.

### 6.4. El recurso con el grupo del dominio

Una vez unido el equipo, los usuarios de `smbpasswd` ya no sirven para entrar por la red: Samba comprueba el usuario y la contraseña contra el controlador.

```bash
sudo setfacl -R -m g:'ASIX\intercambio':rwx /intercambio
sudo setfacl -R -d -m g:'ASIX\intercambio':rwx /intercambio
```

```ini
[intercambio]
   comment = Recurso para el intercambio entre usuarios
   path = /srv/samba/intercambio
   browsable = yes
   read only = yes
   write list = @"ASIX\intercambio"
```

```bash
testparm && sudo systemctl restart smbd
smbclient //localhost/intercambio -U 'ASIX\joseramon'
```

| Cliente | Cómo se conecta |
| --- | --- |
| Equipo fuera del dominio (macOS) | `smb://ASIX;joseramon@IP/intercambio`, o usuario `ASIX\joseramon` en la ventana de conexión |
| Windows unido al dominio | `\\ubuntuserver\intercambio`, sin pedir contraseña |

---

## 7. Parte 3. Automatización con bash y CSV

Lo que se ha hecho a mano para un recurso se automatiza para muchos con el script [`scripts/crear_recursos.sh`](scripts/crear_recursos.sh), que lee un fichero CSV. El script está comentado línea a línea.

### 7.1. El fichero CSV

Ejemplo: [`scripts/recursos.csv`](scripts/recursos.csv)

```csv
nombre;grupo;permiso;descripcion;miembros
informatica;profes_info;rw;Departamento de Informática;joseramon,maria
apuntes_asir;alumnos_asir;ro;Material de 2º ASIR;maria
intercambio2;intercambio;rw;Intercambio entre usuarios del dominio;
```

| Columna | Contenido |
| --- | --- |
| `nombre` | Nombre del recurso y de su carpeta (minúsculas, números y `_`). |
| `grupo` | Grupo del dominio, sin el prefijo `ASIX\`. Si no existe, el script lo crea. |
| `permiso` | `rw` (lectura y escritura) o `ro` (solo lectura). |
| `descripcion` | Texto que ven los clientes. |
| `miembros` | Usuarios del dominio separados por comas. Puede quedar vacía. Los usuarios tienen que existir: el script no crea usuarios. |

### 7.2. Qué hace el script

```mermaid
flowchart LR
    A["Leer línea<br/>del CSV"] --> B["Validar<br/>nombre y permiso"]
    B --> C["Grupo: crearlo en el AD<br/>si falta y añadir miembros"]
    C --> D["Carpeta:<br/>mkdir, chmod 755, ACL"]
    D --> E["Recurso: bloque en<br/>smb-shares.conf"]
    E --> F["testparm y recarga<br/>(si falla, restaura la copia)"]
```

Los recursos no se escriben en `smb.conf`, sino en `/etc/samba/smb-shares.conf`, que se carga desde `smb.conf` con un `include`. Así la configuración general y los recursos quedan en ficheros separados.

### 7.3. Requisitos

```bash
sudo apt install adcli krb5-user
```

Al **final** de `/etc/samba/smb.conf` hay que añadir, una sola vez:

```ini
include = /etc/samba/smb-shares.conf
```

En Active Directory tiene que existir la unidad organizativa donde se crean los grupos (`OU=Samba,DC=asix,DC=mz`; se cambia en la variable `OU` del script).

### 7.4. Las partes del script

**Leer el CSV.** El fichero se lee por el descriptor 3 y no por la entrada estándar, para que el teclado quede libre cuando `kinit` pida la contraseña:

```bash
while IFS=';' read -r -u 3 NOMBRE GRUPO PERM DESC MIEMBROS; do
    MIEMBROS=${MIEMBROS%$'\r'}      # quita el \r de un CSV guardado desde Excel
    G="$DOM\\$GRUPO"                # ASIX\grupo
    ...
done 3< <(tail -n +2 "$CSV")        # tail -n +2 salta la cabecera
```

**Crear el grupo si no existe.** Se pide un ticket de Kerberos del administrador (una sola vez) y se crea el grupo en el DC con `adcli`:

```bash
asegurar_ticket() {
    klist -s && return 0                    # ya hay un ticket válido
    kinit "$ADMIN@$REALM" || return 1       # pide la contraseña
    TICKET_PROPIO=1
}

crear_grupo() {
    local grupo=$1 recurso=$2
    asegurar_ticket || return 1
    adcli create-group "$grupo" --domain="$DOMINIO" --domain-ou="$OU" \
        --description="Acceso al recurso $recurso" -C || return 1
    net cache flush                         # winbind recordaba que no existía
    for _ in 1 2 3 4 5; do
        getent group "$DOM\\$grupo" >/dev/null && return 0
        sleep 2
    done
    return 1
}
```

Al terminar, una trampa (`trap ... EXIT`) destruye el ticket con `kdestroy` para no dejar abiertas las credenciales de administrador.

**Añadir los miembros de la quinta columna.** Solo se añaden los usuarios que existen y que todavía no están en el grupo:

```bash
anadir_miembros() {
    local grupo=$1 lista=$2 usuario
    for usuario in ${lista//,/ }; do        # cambia las comas por espacios
        getent passwd "$DOM\\$usuario" >/dev/null \
            || { log "ERROR: no existe $usuario"; continue; }
        es_miembro "$grupo" "$usuario" && continue
        asegurar_ticket || return 1
        adcli add-member "$grupo" "$usuario" --domain="$DOMINIO" -C \
            && { log "$usuario añadido a $grupo"; MIEMBROS_NUEVOS=1; }
    done
}
```

**Carpeta y permisos.** Primero `chmod` y después `setfacl`:

```bash
RUTA="$BASE/$NOMBRE"
mkdir -p "$RUTA"
chmod 755 "$RUTA"
[[ $PERM == rw ]] && P=rwx || P=rx
setfacl -R -m g:"$G":$P "$RUTA"
setfacl -R -d -m g:"$G":$P "$RUTA"
```

**Bloque del recurso** en `smb-shares.conf`:

```bash
cat >> "$SHARES" <<EOF

[$NOMBRE]
   comment = $DESC
   path = $RUTA
   browseable = yes
   valid users = @"$G"
   read only = $([[ $PERM == rw ]] && echo no || echo yes)
EOF
```

**Validar y aplicar.** `testparm` lee `smb.conf` y, por el `include`, también `smb-shares.conf`:

```bash
if testparm -s "$CONF" >/dev/null 2>&1; then
    smbcontrol all reload-config            # no corta las conexiones abiertas
else
    cp "$BACKUP" "$SHARES"                  # restaura la copia de seguridad
    exit 1
fi
```

### 7.5. Ejecutarlo y comprobarlo

```bash
chmod +x crear_recursos.sh
sudo ./crear_recursos.sh recursos.csv

cat /etc/samba/smb-shares.conf
getfacl /srv/samba/informatica
wbinfo --group-info='ASIX\alumnos_asir'
smbclient -L localhost -U 'ASIX\joseramon'
sudo tail /var/log/samba_recursos.log
```

Salida de ejemplo:

```text
Usuario ASIX\maria añadido al grupo profes_info
OK informatica -> ASIX\profes_info (rw)
El grupo ASIX\alumnos_asir no existe en el dominio: se crea
Grupo ASIX\alumnos_asir creado en el AD (OU=Samba,DC=asix,DC=mz)
Usuario ASIX\maria añadido al grupo alumnos_asir
OK apuntes_asir -> ASIX\alumnos_asir (ro)
OK intercambio2 -> ASIX\intercambio (rw)
Configuración correcta; Samba recargado
Ticket de Kerberos destruido
```

El script se puede ejecutar varias veces: no duplica recursos, y si se añaden usuarios al CSV los mete en su grupo aunque el recurso ya exista.

> **Importante:** un usuario añadido a un grupo tiene que volver a iniciar sesión (o reconectar el recurso) para que el cambio tenga efecto. Linux y Samba calculan los grupos al iniciar la sesión.

### 7.6. Ampliación propuesta

Un segundo script que elimine recursos: quita el bloque de `smb-shares.conf` y archiva la carpeta en un `.tar.gz` en lugar de borrarla.

---

## 8. Problemas habituales

| Síntoma | Causa | Solución |
| --- | --- | --- |
| `realm join`: `Client not found in Kerberos database` | La cuenta se llama `Administrador` | `-U Administrador` |
| `realm discover` no encuentra el dominio | El DNS de Ubuntu no apunta al controlador | Revisar netplan y `resolvectl status` |
| Error de Kerberos `Clock skew too great` | Horas distintas | `chronyc sources`; revisar la hora del controlador |
| `hostname` devuelve `ubuntuserver.asix.mz` | Nombre largo en `/etc/hostname` | `sudo hostnamectl hostname ubuntuserver` |
| El servidor tiene una hora menos | Zona horaria en UTC | `sudo timedatectl set-timezone Europe/Madrid` |
| `wbinfo -t`: `WBC_ERR_WINBIND_NOT_AVAILABLE` | winbind parado, o comando sin `sudo` | `sudo wbinfo -t`; `sudo systemctl enable --now winbind` |
| El cliente dice «No tienes permiso» y el log muestra `vfs_ChDir(...) failed: Permission denied` | Carpeta con permisos `700`, o máscara de la ACL en `r-x` | `chmod 755` y repetir los `setfacl` |
| El AD tiene al usuario en el grupo, pero `id` no lo muestra | winbind usa los grupos del último inicio de sesión | `wbinfo -a 'ASIX\usuario'`; si no basta, parar `smbd` y `winbind`, borrar `netsamlogon_cache.tdb` y `winbindd_cache.tdb` y arrancar |
| El cliente no pide contraseña y sigue sin poder escribir | Reutiliza una sesión abierta antes del cambio | Desconectar el recurso; `sudo smbstatus -b` y `sudo kill <PID>`; volver a conectar |
| El recurso aparece con testparm available = no | No está 100% claro cual es la causa | Debe de estar ese parámetro en smb.con. Buscar con grep available /etc/samba. O recuperar la copia .orig y volver a editarlo |

Para ver el error real, cada cliente tiene su propio log:

```bash
sudo smbcontrol smbd debug 3
sudo tail -f /var/log/samba/log.<IP-del-cliente>
sudo smbcontrol smbd debug 0        # al terminar
```

---

## 9. Tres capas deciden el acceso

| Capa | Qué decide |
| --- | --- |
| **Active Directory** | Quién es el usuario y a qué grupos pertenece. |
| **Samba** | Qué recursos se publican y quién puede conectarse y escribir (`smb.conf` y `smb-shares.conf`). |
| **Linux** | Permisos y ACL de la carpeta. Tiene la última palabra. |

Samba nunca da más permisos que el sistema de ficheros. Cuando algo falla, hay que comprobar las tres capas.

---

## 10. Referencias

- [Samba, sitio oficial](https://www.samba.org/)
- [Ubuntu Server: Samba como miembro de un dominio de Active Directory](https://ubuntu.com/server/docs/how-to/samba/member-server-in-an-ad-domain/)
- [Notas de la versión de Ubuntu 26.04 LTS](https://documentation.ubuntu.com/release-notes/26.04/)
- *Using Samba*, 3.ª edición, Gerald Carter, Jay Ts y Robert Eckstein, O'Reilly.
- *The Debian Administrator's Handbook*, Raphaël Hertzog y Roland Mas.

---

<p align="center"><sub>IES Marcos Zaragoza · Administración de Sistemas Operativos (ASO)</sub></p>
