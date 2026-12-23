# Keycloak with the NUTFes extensions (extensions/), built once so the server starts optimized.
# Bump KEYCLOAK_VERSION together with keycloak.version in extensions/pom.xml.
ARG KEYCLOAK_VERSION=26.8.2

FROM maven:3.9.11-eclipse-temurin-21 AS extensions
WORKDIR /src
COPY extensions/pom.xml .
RUN mvn -q -B dependency:go-offline
COPY extensions/src ./src
RUN mvn -q -B package

FROM quay.io/keycloak/keycloak:${KEYCLOAK_VERSION} AS builder
# Build-time options: changing these needs a rebuild.
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true \
    KC_METRICS_ENABLED=true
COPY --from=extensions /src/target/nutfes-keycloak-extensions.jar /opt/keycloak/providers/
# NUTMEG's login theme (the error pages people see: refused address, disabled account).
COPY themes/ /opt/keycloak/themes/
RUN /opt/keycloak/bin/kc.sh build

FROM quay.io/keycloak/keycloak:${KEYCLOAK_VERSION}
COPY --from=builder /opt/keycloak/ /opt/keycloak/
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
