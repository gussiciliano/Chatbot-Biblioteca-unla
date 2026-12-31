# 🛠️ Entorno de desarrollo

Levanta la aplicación, MySQL y Ollama con Docker Compose. Los cambios en el código se aplican solos con Compose Watch.

> ⚠️ **Antes de empezar:** la aplicación corre dentro del contenedor con **tu mismo UID y GID** del host. Hay que guardarlos en el `.env` con los dos comandos `echo` del paso 2 de la puesta en marcha. Se ejecutan **una sola vez**, antes del primer arranque. Si no se hace, el entorno no queda configurado con tu usuario y no arrancara.

## Requisitos

- Linux o WSL 2, con **Docker Engine** y el plugin **Compose** (sin Docker Desktop). Compose debe soportar `watch` con `sync+exec` (2.32 o superior).
- Tu usuario en el grupo `docker`.

## Puesta en marcha

```bash
# 1. Crear la configuración local y completar los valores
cp .env.example .env

# 2. Guardar tu UID y GID (una sola vez; en WSL, ejecutarlos dentro de WSL)
echo "HOST_UID=$(id -u)" >> .env
echo "HOST_GID=$(id -g)" >> .env

# 3. Construir, levantar y vigilar los cambios
docker compose -f docker-compose.dev.yml up --build --watch
```

La primera vez se descargan los modelos de Ollama (~800 MB) y la app espera a que terminen. Queda en `http://localhost:8080`.

## Servicios

| Servicio | Función |
|---|---|
| `chat-bot-unla` | Aplicación Spring Boot (etapa `dev` del `Dockerfile`) |
| `db` | MySQL 8.0 |
| `ollama` | Servidor de modelos (solo accesible por la red interna) |
| `ollama-model-init` | Descarga `nomic-embed-text` y `qwen3:0.6b` y termina |

## Usuario del contenedor

La aplicación corre como `devuser`, un usuario sin privilegios creado con el `HOST_UID` y `HOST_GID` de tu `.env`. Para comprobarlo:

```bash
docker compose -f docker-compose.dev.yml exec chat-bot-unla id -u   # debe coincidir con tu `id -u`
```

Las dependencias de Maven se guardan en `/home/devuser/.m2` (volumen `maven-cache`).

## Cambios en el código

No hay bind mounts: Compose Watch copia los cambios al contenedor.

| Cambio | Qué pasa |
|---|---|
| `src/` | Se sincroniza, compila y DevTools reinicia la app |
| `pom.xml` | Se sincroniza y se reinicia el contenedor |
| Otros archivos | `docker compose -f docker-compose.dev.yml up --build` |

## Comandos útiles

```bash
# Logs de la app
docker compose -f docker-compose.dev.yml logs -f chat-bot-unla

# Modelos instalados
docker compose -f docker-compose.dev.yml exec ollama ollama list

# Detener (conserva los datos)
docker compose -f docker-compose.dev.yml down
```

Los datos persisten en los volúmenes `db-data`, `ollama-data` y `maven-cache`. `down -v` los borra.

## Limitaciones

- La base nueva no tiene usuarios ni perfiles: no se puede entrar al panel hasta cargar datos iniciales.
- Sin internet en el primer arranque, la app no inicia (espera la descarga de los modelos).
- Si ya usás el puerto 3306, cambiá `DB_HOST_PORT` en el `.env`.
- Si cambiás `HOST_UID` o `HOST_GID` después del primer arranque, borrá el volumen `maven-cache` (queda con el dueño anterior) y ejecutá de nuevo `up --build`.