<p align="center">
  <img src="img/generalitat.gif" alt="Generalitat Valenciana" height="45">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="img/union-europea.png" alt="Unión Europea. Fondo Social Europeo" height="45">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="img/ies-marcos-zaragoza.png" alt="IES Marcos Zaragoza" height="45">
</p>

# Samba en Ubuntu Server 26.04

**Recursos compartidos, Active Directory y OpenMediaVault**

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
7. [Parte 3. Samba y OpenMediaVault](#7-parte-3-samba-y-openmediavault)
8. [Problemas habituales](#8-problemas-habituales)
9. [Tres capas deciden el acceso](#9-tres-capas-deciden-el-acceso)
10. [Referencias](#10-referencias)

---

## 1. Qué vamos a hacer

La práctica tiene tres partes. Las dos primeras se hacen sobre la misma máquina Ubuntu Server:

| Parte | Qué se hace |
| --- | --- |
| **1. Samba independiente** | Ubuntu Server comparte la carpeta `/intercambio` con usuarios y grupos locales del propio servidor. |
| **2. Active Directory** | Ubuntu se une al dominio `asix.mz` y el acceso se controla con usuarios y grupos creados en el controlador de dominio. |
| **3. OpenMediaVault** | El NAS que ya conocéis también comparte con Samba. Se ve qué tiene en común con nuestro servidor y cómo conectarlos. |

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
   path = /home/intercambio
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
| Cargar otro fichero | `include` | `/etc/samba/recursos.conf` |

`%h` se sustituye por el nombre del equipo y `%m` por el nombre del cliente. Por eso cada cliente tiene su propio fichero de log.

### 3.2. Opciones de un recurso compartido

```ini
[intercambio]
   comment = Recursos compartidos
   path = /home/intercambio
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
   path = /home/compartido
   read only = yes

# Lectura para todos; escritura solo para el grupo
[compartido]
   path = /home/compartido
   read only = yes
   write list = @grupo1

# Escritura para todos menos usuario1, que solo lee
[compartido]
   path = /home/compartido
   writable = yes
   read list = usuario1

# Solo entran usuario1 (lectura) y usuario2 (lectura y escritura)
[compartido]
   path = /home/compartido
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

El servidor comparte `/intercambio` y gestiona sus propias cuentas.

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

- El directorio compartido es `/intercambio` y se ve desde el entorno de red.
- Los usuarios del grupo `intercambio` pueden escribir.
- El resto de usuarios solo puede leer.
- El usuario `joseramon` pertenece al grupo `intercambio`.

**1. Crear el directorio.** Se deja lectura y entrada para los demás (`755`), porque el resto de usuarios tiene que poder leer:

```bash
sudo mkdir /intercambio
sudo chmod 755 /intercambio
```

**2. Crear el grupo y darle permisos con ACL.** La ACL por defecto (`-d`) hace que lo que se cree dentro herede el permiso:

```bash
sudo groupadd intercambio
sudo setfacl -R -m g:intercambio:rwx /intercambio
sudo setfacl -R -d -m g:intercambio:rwx /intercambio
getfacl /intercambio            # tiene que salir mask::rwx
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
   path = /intercambio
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
   path = /intercambio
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

## 7. Parte 3. Samba y OpenMediaVault

OpenMediaVault (OMV) es un sistema para NAS basado en Debian que se administra desde una interfaz web. Su servicio **SMB/CIFS es Samba**: la interfaz web escribe por nosotros el fichero `smb.conf`. Por defecto trabaja como servidor independiente, igual que el de la parte 1.

### 7.1. OpenMediaVault también es Samba

| Lo que hemos hecho a mano en Ubuntu | En la interfaz web de OpenMediaVault |
| --- | --- |
| Instalar Samba y arrancar `smbd` | *Services › SMB/CIFS › Settings › Enabled* |
| `workgroup` en la sección `[global]` | Campo *Workgroup* de esa misma pantalla |
| `adduser` y `smbpasswd -a` | *Users › Users*: crea la cuenta de Linux y la de Samba a la vez |
| `mkdir`, `chmod` y `setfacl` | *Storage › Shared Folders*, con sus permisos y ACL |
| Bloque `[recurso]` en `smb.conf` | *Services › SMB/CIFS › Shares › Create* |
| `read only`, `browseable`, `guest ok` | Casillas del recurso: *Read-only*, *Browseable*, *Public* |
| Cualquier otra opción de `smb.conf` | Campo *Extra options*, general o de cada recurso |
| `testparm` y reiniciar el servicio | Botón para aplicar los cambios pendientes |

> Los nombres de los menús pueden variar según la versión de OMV y el idioma de la interfaz.

En OMV **no se edita `smb.conf` a mano**: la interfaz lo vuelve a generar y los cambios se pierden. Las opciones que la interfaz no ofrece se escriben en *Extra options*.

Actividad: entrar por SSH en el OMV y reconocer las secciones y opciones que se han visto en esta práctica.

```bash
testparm -s
```

### 7.2. Tres formas de conectar OMV con nuestro servidor

```mermaid
flowchart LR
    cli["Clientes<br/>Windows, macOS, Linux"]
    ubu["ubuntuserver<br/>Samba, miembro del dominio"]
    omv["OpenMediaVault<br/>Samba"]
    dc["Controlador de dominio<br/>asix.mz"]

    cli -- "1 · SMB" --> ubu
    cli -- "1 · SMB" --> omv
    omv -- "2 · monta un recurso" --> ubu
    ubu <-- "winbind" --> dc
    omv -. "3 · unirse al dominio" .-> dc
```

| Forma | En qué consiste | Dificultad |
| --- | --- | --- |
| **1. Los mismos clientes usan los dos servidores** | Windows, macOS o Linux se conectan a `\\ubuntuserver\recurso` y a `\\omv\recurso` con el mismo protocolo. Basta con que estén en la misma red. | La más sencilla |
| **2. OMV como cliente de nuestro servidor Samba** | OMV monta un recurso de `ubuntuserver` como si fuera un disco más, con el plugin *Remote Mount*. Sirve para copias de seguridad o para volver a compartirlo. | Media |
| **3. Las mismas cuentas: OMV en el dominio** | OMV es Debian, así que puede unirse a `asix.mz` con `realm join` y winbind, como se hizo en Ubuntu. La interfaz web no lo ofrece: se hace por consola. | Avanzada |

### 7.3. OMV como cliente de nuestro servidor Samba

1. **Instalar el plugin Remote Mount:** *System › Plugins › openmediavault-remotemount* (necesita omv-extras).
2. ***Storage › Remote Mount › Create*:** *Mount type* SMB/CIFS, *Server* `192.168.100.10`, *Share* `intercambio`.
3. **Usuario del dominio:** *Username* `joseramon`, su contraseña y, en *Options*, añadir `domain=ASIX`.
4. **Usarlo como un disco más:** en *Storage › Shared Folders*, crear una carpeta sobre ese sistema de ficheros.

Lo que hace el plugin por debajo es un montaje de tipo `cifs`, el mismo que se usaría en cualquier Linux:

```bash
sudo apt install cifs-utils
sudo mkdir /mnt/intercambio
sudo mount -t cifs //192.168.100.10/intercambio /mnt/intercambio \
    -o username=joseramon,domain=ASIX
```

Y al revés, Ubuntu como cliente de OMV:

```bash
smbclient -L //IP-de-omv -U usuario
smbclient //IP-de-omv/recurso -U usuario
```

> OMV tiene que llegar por red al servidor (la misma red o una ruta entre ellas). El usuario que se indica en el montaje es el que decide qué se puede leer y escribir.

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
| **Samba** | Qué recursos se publican y quién puede conectarse y escribir (`smb.conf`, a mano o desde OpenMediaVault). |
| **Linux** | Permisos y ACL de la carpeta. Tiene la última palabra. |

Samba nunca da más permisos que el sistema de ficheros. Cuando algo falla, hay que comprobar las tres capas.

---

## 10. Referencias

- [Samba, sitio oficial](https://www.samba.org/)
- [Ubuntu Server: Samba como miembro de un dominio de Active Directory](https://ubuntu.com/server/docs/how-to/samba/member-server-in-an-ad-domain/)
- [Notas de la versión de Ubuntu 26.04 LTS](https://documentation.ubuntu.com/release-notes/26.04/)
- [OpenMediaVault: documentación del servicio SMB/CIFS](https://docs.openmediavault.org/en/latest/administration/services/samba.html)
- *Using Samba*, 3.ª edición, Gerald Carter, Jay Ts y Robert Eckstein, O'Reilly.
- *The Debian Administrator's Handbook*, Raphaël Hertzog y Roland Mas.

---

<p align="center"><sub>IES Marcos Zaragoza · Administración de Sistemas Operativos (ASO)</sub></p>
