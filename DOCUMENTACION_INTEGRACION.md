# Práctica: Integración de Apache con LDAP

**Alumno:** Jose Alejandro López García

## 1. Objetivo de la práctica

El objetivo es restringir el acceso a la ruta `/privado` de nuestro servidor web Apache. La idea es que, en lugar de usar usuarios locales de Apache, la autenticación se valide contra un servidor OpenLDAP y que únicamente puedan entrar los usuarios que formen parte del grupo `webusers`.

## 2. Escenario e infraestructura

Todo el laboratorio se ha desplegado de forma automatizada con Vagrant y VirtualBox utilizando la imagen `debian/bookworm64`. La red cuenta con tres máquinas virtuales:

| Máquina | Nombre FQDN | Dirección IP | Rol en el escenario |
| :--- | :--- | :--- | :--- |
| `dns` | dns.josealejandro.test | 192.168.57.5 | Servidor DNS con BIND9 (resolución directa e inversa) |
| `negocio` | negocio.josealejandro.test | 192.168.57.7 | Servidor web Apache donde alojamos la web |
| `ldap` | ldap.josealejandro.test | 192.168.57.8 | Servidor de directorio OpenLDAP (demonio `slapd`) |

## 3. Estructura del árbol LDAP

El directorio se ha organizado bajo el dominio `dc=josealejandro,dc=test` con la siguiente jerarquía:

```text
dc=josealejandro,dc=test
├── ou=Usuarios
│   └── uid=jdoe
├── ou=Grupos
│   └── cn=webusers   (memberUid: jdoe)
└── cn=ldap-reader
```

Para poblar el directorio he preparado varios archivos `.ldif` dentro de la carpeta `files/ldif/` y los he cargado en el servidor. Las claves no se guardan en texto plano, sino como hash SSHA generado mediante `slappasswd`.

## 4. Configuración en el servidor Apache

En la máquina `negocio` he habilitado los módulos `ldap` y `authnz_ldap` y he creado el archivo de configuración `/etc/apache2/conf-available/ldap-auth.conf` con estas directivas:

```apache
<Location "/privado">
    AuthType Basic
    AuthName "Acceso LDAP"
    AuthBasicProvider ldap
    AuthLDAPURL "ldap://192.168.57.8:389/ou=Usuarios,dc=josealejandro,dc=test?uid?sub?(objectClass=inetOrgPerson)"
    AuthLDAPBindDN "cn=ldap-reader,dc=josealejandro,dc=test"
    AuthLDAPBindPassword "********"
    AuthLDAPGroupAttribute memberUid
    AuthLDAPGroupAttributeIsDN off
    Require ldap-group cn=webusers,ou=Grupos,dc=josealejandro,dc=test
</Location>
```

### 4.1. Cómo funciona la URL y el filtro de búsqueda

La directiva `AuthLDAPURL` le indica a Apache dónde y cómo buscar al usuario que intenta conectarse:

| Fragmento | Qué hace exactamente |
| :--- | :--- |
| `ldap://192.168.57.8:389` | Indica el protocolo LDAP sin cifrar, la IP del servidor y el puerto estándar |
| `ou=Usuarios,dc=josealejandro,dc=test` | Es la rama base desde donde empieza a buscar |
| `uid` | El atributo que tiene que coincidir con el usuario que escribe la persona en el navegador |
| `sub` | Busca en toda la rama y sus subniveles |
| `(objectClass=inetOrgPerson)` | Filtro para asegurarnos de que solo busca cuentas de persona |

Cuando alguien intenta entrar como `jdoe`, Apache junta estos parámetros y lanza al servidor LDAP el filtro `(&(objectClass=inetOrgPerson)(uid=jdoe))`.

### 4.2. Por qué usar la cuenta `ldap-reader`

Apache necesita conectarse primero al directorio para localizar el DN completo del usuario (`jdoe`). Una vez lo encuentra, intenta hacer un *bind* usando ese DN y la contraseña que ha puesto el usuario; si el servidor LDAP lo valida, le deja pasar.

Para esa primera búsqueda inicial he creado la cuenta específica `cn=ldap-reader` en lugar de usar el usuario `admin`. Como la contraseña de lectura va escrita dentro del archivo de configuración de Apache, usar `admin` sería un riesgo grave si alguien lee ese fichero, ya que tiene control total para modificar o borrar todo el árbol. `ldap-reader` solo tiene permisos de consulta.

### 4.3. Control de acceso por grupo

No basta con tener una cuenta válida en el LDAP; con `Require ldap-group` obligo a que el usuario pertenezca también al grupo `webusers`. Como estamos usando grupos de tipo `posixGroup`, el atributo `memberUid` guarda directamente el identificador del usuario (`jdoe`) en lugar de su DN completo. Por ese motivo hay que añadir `AuthLDAPGroupAttributeIsDN off`, para que Apache sepa cómo compararlo.

## 5. Pruebas de funcionamiento

Para comprobar que todo responde como debería, he realizado las siguientes verificaciones desde terminal:

| Comando / Prueba | Comportamiento observado |
| :--- | :--- |
| `ldapsearch` sobre `dc=josealejandro,dc=test` | Lista correctamente todas las unidades organizativas, usuarios y grupos creados |
| `ldapwhoami` como `jdoe` (clave correcta) | Devuelve el DN completo del usuario (`uid=jdoe,ou=Usuarios...`) |
| `ldapwhoami` como `jdoe` (clave errónea) | Rechaza el acceso devolviendo `Invalid credentials (49)` |
| `curl` a `/privado/` como `jdoe` (clave correcta) | El servidor web responde con código `200 OK` y muestra el contenido |
| `curl` a `/privado/` (clave errónea o usuario fuera del grupo) | Devuelve error `401 Unauthorized` |

Todas las capturas de pantalla que demuestran estas pruebas están guardadas en la carpeta `capturas/`.

## 6. Problemas encontrados durante el desarrollo

- **Caracteres extraños al pegar en consola:** Al copiar y pegar bloques de comandos en Git Bash de Windows, la terminal metía secuencias como `^[[200~` y daba el error `command not found`. Lo solucioné pegando directamente con el botón derecho del ratón.

- **Avisos de saltos de línea en Git:** Al hacer `git add`, Git mostró advertencias sobre la conversión de finales de línea de Linux (`LF`) a Windows (`CRLF`). No afectó al funcionamiento porque son solo avisos informativos.

## 7. Consideraciones de seguridad (Entorno real vs. Laboratorio)

Hay que tener en cuenta que este montaje está pensado únicamente para un entorno de pruebas local y tiene varias carencias si quisiéramos llevarlo a producción:

- **Tráfico sin cifrar:** Tanto las peticiones HTTP como las consultas LDAP viajan en texto claro por la red, por lo que un atacante haciendo *sniffing* podría interceptar las credenciales.

- **Contraseña visible en configuración:** La clave de `ldap-reader` está escrita en texto plano dentro de `ldap-auth.conf`. Aunque le he puesto permisos `600` y no lo he subido al repositorio Git, sigue estando ahí.

- **Permisos por defecto en OpenLDAP:** Las listas de control de acceso (ACL) que trae Debian por defecto son bastante permisivas y no limitan la lectura del directorio exclusivamente a `ldap-reader`.

- **Contraseñas sencillas:** Para agilizar las pruebas he utilizado claves fáciles de recordar.

Para desplegar esto en un entorno real habría que habilitar certificados SSL/TLS (HTTPS en Apache y LDAPS o StartTLS en OpenLDAP), configurar reglas ACL estrictas de mínimo privilegio y establecer políticas de contraseñas robustas.

