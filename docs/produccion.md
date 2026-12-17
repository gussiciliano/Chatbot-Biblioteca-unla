# 🐳 Entorno de producción

## ⚙️ Requisitos previos

- **Linux**, o **WSL 2** en Windows con cualquier distribución que Docker Engine soporte oficialmente (por ejemplo Ubuntu, Debian o Fedora). Estos pasos se probaron en Ubuntu.
  - Tiene que ser WSL **2**: Docker Engine necesita un kernel de Linux real, y WSL 1 no lo tiene. Para ver la versión, en PowerShell: `wsl -l -v` (columna `VERSION`).
- **Docker Engine** y el plugin **Docker Compose**, instalados desde el [repositorio oficial de Docker](https://docs.docker.com/engine/install/) siguiendo las instrucciones de tu distribución. No se usa Docker Desktop.
- Tu usuario tiene que poder usar Docker sin `sudo` (pertenecer al grupo `docker`).
- Conexión a internet para el primer build.

Para comprobar que está todo instalado:

```bash
docker --version
docker compose version
```

Usá siempre `docker compose`, con espacio. El comando `docker-compose`, con guion, es una herramienta vieja y no se usa en este proyecto.

---

## 🏗️ Construir la imagen

Desde la raíz del repositorio:

```bash
docker build -t chatbot-unla .
```

- `-t chatbot-unla` le pone nombre a la imagen.
- `.` indica que el contexto de build es la carpeta actual, la raíz del repositorio.

La primera vez tarda unos **2 minutos**, porque descarga la imagen base, Maven y todas las dependencias del proyecto. Después, si sólo cambia el código, tarda unos **20 segundos**: las dependencias quedan en caché mientras no cambie el `pom.xml`.

---

## 🧱 Cómo está armada la imagen

El [`Dockerfile`](../Dockerfile) usa un build **multi-stage** con dos etapas:

| Etapa | Imagen base | Qué hace |
|---|---|---|
| `build` | `eclipse-temurin:17-jdk-noble` | Compila el proyecto con el wrapper de Maven (`mvnw`) y genera el `.jar`. Se descarta al terminar. |
| `production` | `eclipse-temurin:17-jre-noble` | Contiene sólo el JRE y el `.jar`. Es la imagen que se ejecuta. |

Características de la imagen final:

- **No corre como root:** la aplicación se ejecuta con el usuario de sistema `appuser`, que no tiene shell de inicio de sesión.
- **Sin credenciales:** `application.properties` sólo tiene referencias a variables de entorno; los valores se pasan al arrancar el contenedor (ver "Configuración", más abajo).
- **Sin herramientas de desarrollo:** no incluye el JDK, Maven ni el código fuente.
- **Tests salteados en el build:** `-DskipTests` compila los tests pero no los ejecuta, para que construir la imagen no dependa de una base de datos.
- **Caché de dependencias:** primero se copian el wrapper y el `pom.xml` y se descargan las dependencias; recién después se copia `src/`. Así, un cambio de código no vuelve a descargarlas.

El archivo [`.dockerignore`](../.dockerignore) evita que se envíen al build el historial de git, las compilaciones locales (`target/`), los archivos `.env` y la configuración de los editores.

---

## ✅ Verificar la imagen

```bash
# Debe responder "appuser": la aplicación no corre como root
docker run --rm --entrypoint whoami chatbot-unla

# Debe fallar con "executable file not found": la imagen no tiene compilador
docker run --rm --entrypoint javac chatbot-unla -version

# Muestra el tamaño de la imagen (alrededor de 500 MB)
docker images chatbot-unla
```

Para revisar sólo la etapa de compilación, por ejemplo si el build falla:

```bash
docker build --target build -t chatbot-build .
docker run --rm chatbot-build ls target
```

Tiene que aparecer `Chatbot-Biblioteca-unla-0.0.1-SNAPSHOT.jar`.

---

## 🔐 Configuración

La imagen no contiene credenciales. La configuración que cambia según dónde se ejecute la aplicación se pasa por variables de entorno al arrancar el contenedor:

| Variable | Qué es |
|---|---|
| `DB_URL` | URL de conexión a MySQL. El formato está en [`.env.example`](../.env.example). |
| `DB_USERNAME` | Usuario de MySQL. |
| `DB_PASSWORD` | Contraseña de ese usuario. |
| `MAIL_USERNAME` | Cuenta de correo desde la que la aplicación envía los mails. |
| `MAIL_PASSWORD` | Contraseña de aplicación de esa cuenta (no la contraseña normal). |

Las variables se escriben en un archivo `.env`, que se crea a partir de la plantilla:

```bash
cp .env.example .env
```

- El `.env` está en el `.gitignore` y en el `.dockerignore`: **nunca se sube al repositorio ni entra en la imagen**. Lo que se versiona es sólo la plantilla, `.env.example`, sin valores.
- Formato `NOMBRE=valor`, una por línea, **sin espacios alrededor del `=` y sin comillas**: `docker run --env-file` rechaza los espacios en el nombre y toma las comillas como parte del valor.

**Todas las variables son obligatorias y no tienen valor por defecto.** Si falta una, es preferible que la aplicación no arranque a que arranque conectada a una base equivocada. El error, eso sí, no dice "falta la variable": Spring deja el texto `${NOMBRE}` tal cual y lo usa como valor. Cómo reconocer cada caso:

| Falta | Qué pasa |
|---|---|
| `DB_URL` | No arranca: `Driver com.mysql.cj.jdbc.Driver claims to not accept jdbcUrl, ${DB_URL}` |
| `DB_USERNAME` | No arranca: `Access denied for user '${DB_USERNAME}'...` |
| `DB_PASSWORD` | No arranca: `Access denied for user '<usuario>'... (using password: YES)`. **Es el mismo error que da una contraseña incorrecta**: antes de revisar la contraseña, confirmar que la variable esté en el `.env`. |
| `MAIL_USERNAME` | No arranca: `Could not resolve placeholder 'MAIL_USERNAME'` |
| `MAIL_PASSWORD` | Arranca, pero falla al enviar un correo. |

---

## 🧪 Probar la imagen con una base de datos temporal

La aplicación necesita MySQL para arrancar. Para probarla sin instalar nada, se levanta una MySQL temporal en una red de Docker y la aplicación se conecta a ella con un `.env` de prueba. Las contraseñas de esta sección son de ejemplo, sólo para esta prueba local.

**1. Crear el `.env` de prueba.** Desde la raíz del repositorio, `cp .env.example .env`, y completarlo así:

```
DB_URL=jdbc:mysql://prueba-mysql:3306/chatbot?useSSL=false&serverTimezone=UTC&allowPublicKeyRetrieval=true
DB_USERNAME=chatbot
DB_PASSWORD=prueba
MAIL_USERNAME=prueba@example.com
MAIL_PASSWORD=no-se-usa
```

- `prueba-mysql`, en la URL, es el nombre del contenedor de MySQL: dentro de una red de Docker, los contenedores se encuentran por nombre. No sirve `localhost`, porque **dentro de un contenedor `localhost` es el propio contenedor**, donde no hay ninguna base de datos.
- En esta prueba no se envían correos, así que alcanza con valores de ejemplo para el mail.

**2. Crear una red y levantar MySQL:**

```bash
docker network create prueba-chatbot

docker run -d --rm --name prueba-mysql --network prueba-chatbot \
  -e MYSQL_ROOT_PASSWORD=prueba-root \
  -e MYSQL_DATABASE=chatbot \
  -e MYSQL_USER=chatbot \
  -e MYSQL_PASSWORD=prueba \
  mysql:8.4
```

Esperar a que MySQL termine de inicializarse: en el log (`docker logs -f prueba-mysql`), el mensaje `ready for connections` aparece dos veces, y la que indica que está listo es la que dice `port: 3306`. Cortar el log con Ctrl+C; MySQL sigue corriendo.

**3. Levantar la aplicación en la misma red:**

```bash
docker run --rm --name prueba-app --network prueba-chatbot -p 8080:8080 --env-file .env chatbot-unla
```

`--env-file .env` carga en el contenedor todas las variables del archivo.

Cuando el log muestre `Started ChatbotApplication`, la aplicación está disponible en http://localhost:8080. El chat todavía no responde: ver "Limitaciones actuales", más abajo.

**4. Limpiar.** Detener la aplicación con Ctrl+C y después:

```bash
docker stop prueba-mysql
docker network rm prueba-chatbot
```

Los dos contenedores se borran solos al detenerse (`--rm`), y la base de datos se descarta con ellos. El `.env` de prueba puede quedar, porque git lo ignora; para usar la aplicación con una base real, hay que reemplazar sus valores.

---
## DOCKER COMPOSE PROD
## Levantar el entorno completo con Docker Compose

[`docker-compose.prod.yml`](../docker-compose.prod.yml) levanta la aplicación, MySQL, Ollama y el reverse proxy. Los comandos se ejecutan desde la raíz del repositorio.

**1. Crear el `.env`** con `cp .env.example .env` y completarlo:

| Variable | Qué poner |
|---|---|
| `CHAT_BOT_UNLA_PORT` | Puerto donde queda la aplicación, por ejemplo `80`. |
| `DB_DATABASE` / `DB_USERNAME` / `DB_PASSWORD` | Base, usuario y contraseña de la aplicación. MySQL los crea al arrancar por primera vez. |
| `DB_URL` | `jdbc:mysql://db:3306/<DB_DATABASE>?useSSL=false&serverTimezone=UTC&allowPublicKeyRetrieval=true` |
| `DB_ROOT_PASSWORD` | Contraseña de `root` de MySQL. Obligatoria. |
| `MAIL_USERNAME` / `MAIL_PASSWORD` | Cuenta de correo y su contraseña de aplicación. |
| `OLLAMA_TAG` | Versión de Ollama, por ejemplo `0.40.22` (vacía usa `latest`). |
| `OLLAMA_BASE_URL` | `http://ollama:11434` |

`DB_HOST_PORT` no se usa en producción.

> Los datos de la base sólo se aplican la primera vez, con el volumen vacío. Si después se cambian, la aplicación falla con `Access denied`: hay que empezar de cero (`down -v`).

**2. Levantar:**

```bash
docker compose -f docker-compose.prod.yml up -d --build
```

**3. Descargar los modelos** (sólo la primera vez; quedan guardados en un volumen):

```bash
docker compose -f docker-compose.prod.yml exec ollama ollama pull nomic-embed-text
docker compose -f docker-compose.prod.yml exec ollama ollama pull qwen3:0.6b
```

**4. Entrar** a http://localhost:`CHAT_BOT_UNLA_PORT`.

### Cómo está armado

- **Servicios:** `proxy` (nginx, [`docker/nginx/default.conf`](../docker/nginx/default.conf)), `chat-bot-unla` (la aplicación), `db` (MySQL) y `ollama`.
- **Sólo el proxy publica un puerto.** La aplicación, MySQL y Ollama no son accesibles desde fuera de Docker.
- **Dos redes:** `frontend` (proxy y aplicación) y `backend` (aplicación, MySQL y Ollama). El proxy no llega a la base ni a Ollama.
- **Volúmenes:** `db-data` (base de datos) y `ollama-data` (modelos). Sobreviven a `docker compose down`.
- **Reinicio:** todos con `restart: unless-stopped`.

### Comandos útiles

```bash
docker compose -f docker-compose.prod.yml ps                     # estado
docker compose -f docker-compose.prod.yml logs -f chat-bot-unla  # logs (Ctrl+C para salir)
docker compose -f docker-compose.prod.yml up -d --build          # actualizar después de un git pull
docker compose -f docker-compose.prod.yml down                   # detener (conserva los datos)
docker compose -f docker-compose.prod.yml down -v                # borrar todo, incluidos base y modelos
```
