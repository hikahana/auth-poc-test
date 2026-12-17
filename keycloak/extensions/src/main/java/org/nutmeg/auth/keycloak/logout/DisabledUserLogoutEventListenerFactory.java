package org.nutmeg.auth.keycloak.logout;

import org.keycloak.Config;
import org.keycloak.events.EventListenerProvider;
import org.keycloak.events.EventListenerProviderFactory;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.KeycloakSessionFactory;

/** Enable per realm by adding {@value #ID} to the realm's event listeners (done in Terraform). */
public class DisabledUserLogoutEventListenerFactory implements EventListenerProviderFactory {

    public static final String ID = "nutfes-disabled-user-logout";

    @Override
    public String getId() {
        return ID;
    }

    @Override
    public EventListenerProvider create(KeycloakSession session) {
        return new DisabledUserLogoutEventListener(session);
    }

    @Override
    public void init(Config.Scope config) {
    }

    @Override
    public void postInit(KeycloakSessionFactory factory) {
    }

    @Override
    public void close() {
    }
}
