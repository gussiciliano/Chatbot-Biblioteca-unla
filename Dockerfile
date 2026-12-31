#Se genera una etapa base
FROM eclipse-temurin:17-jdk-noble AS base

WORKDIR /app

#Copiamos el wrapper de maven del propio proyecto para que todos usen el mismo y no varie.
COPY mvnw .
COPY .mvn/ .mvn/

RUN chmod +x mvnw

#Etapa de desarrollo
FROM base AS dev

ARG UID
ARG GID

# Se elimina "ubuntu", que la imagen trae con el 1000
RUN (userdel -r ubuntu || true) \
    && groupadd -g ${GID} devgroup \
    && useradd -u ${UID} -g devgroup -m -s /bin/bash devuser \
    && mkdir -p /home/devuser/.m2 \
    && chown -R devuser:devgroup /app /home/devuser/.m2

COPY --chown=devuser:devgroup pom.xml .
COPY --chown=devuser:devgroup src src

USER devuser

CMD ["./mvnw", "-B", "spring-boot:run"]

# ETAPA DE CONSTRUCCION: COMPILA EL PROYECTO Y GENERA EL .JAR
FROM eclipse-temurin:17-jdk-noble AS build

WORKDIR /app

# Dependencias primero: esta capa sólo se rehace si cambia el pom.xml
COPY mvnw .
COPY .mvn .mvn
COPY pom.xml .
RUN chmod +x mvnw && ./mvnw -B dependency:go-offline

# Código al final: un cambio en src/ no vuelve a descargar dependencias
COPY src src
RUN ./mvnw -B package -DskipTests

# Etapa final: sólo el JRE y el .jar, ejecutado con un usuario sin privilegios
FROM eclipse-temurin:17-jre-noble AS production

WORKDIR /app

RUN useradd --system --shell /usr/sbin/nologin appuser

COPY --from=build /app/target/Chatbot-Biblioteca-unla-0.0.1-SNAPSHOT.jar app.jar

USER appuser

EXPOSE 8080

ENTRYPOINT ["java", "-jar", "app.jar"]

