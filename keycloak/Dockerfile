# Keycloak with the NUTFes extensions (extensions/), built once so the server starts optimized.
# Bump KEYCLOAK_VERSION together with keycloak.version in extensions/pom.xml.
ARG KEYCLOAK_VERSION=26.8.2

FROM maven:3.9.11-eclipse-temurin-21 AS extensions
WORKDIR /src
COPY extensions/pom.xml .
RUN mvn -q -B dependency:go-offline
COPY extensions/src ./src
RUN mvn -q -B package

# keycloak-restrict-client-auth (MIT, https://github.com/sventorben/keycloak-restrict-client-auth):
# only members of the 実行委員 group get into staff-only screens, on every path (SSO, refresh).
# Pinned by checksum. On a Keycloak upgrade, take the release built for that Keycloak version.
FROM maven:3.9.11-eclipse-temurin-21 AS restrict-client-auth
ARG RESTRICT_CLIENT_AUTH_VERSION=v26.2.0
ARG RESTRICT_CLIENT_AUTH_SHA256=940cab0547afb30f1e41446c927207482f9f213d180ad99f18d8ab636c6171a3
RUN curl -fsSL -o /keycloak-restrict-client-auth.jar \
      "https://github.com/sventorben/keycloak-restrict-client-auth/releases/download/${RESTRICT_CLIENT_AUTH_VERSION}/keycloak-restrict-client-auth.jar" \
    && echo "${RESTRICT_CLIENT_AUTH_SHA256}  /keycloak-restrict-client-auth.jar" | sha256sum -c -

FROM quay.io/keycloak/keycloak:${KEYCLOAK_VERSION} AS builder
# Build-time options: changing these needs a rebuild.
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true \
    KC_METRICS_ENABLED=true
COPY --from=extensions /src/target/nutfes-keycloak-extensions.jar /opt/keycloak/providers/
COPY --from=restrict-client-auth /keycloak-restrict-client-auth.jar /opt/keycloak/providers/
# NUTMEG's login theme (login and sign-up for general users, and the error pages).
COPY themes/ /opt/keycloak/themes/
RUN /opt/keycloak/bin/kc.sh build

FROM quay.io/keycloak/keycloak:${KEYCLOAK_VERSION}
COPY --from=builder /opt/keycloak/ /opt/keycloak/
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
