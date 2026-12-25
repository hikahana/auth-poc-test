package org.nutmeg.auth.keycloak.email;

import org.keycloak.models.ClientModel;

/** Which screens (clients) general users may get an account through. */
public final class NutfesClients {

    /**
     * Client attribute Terraform sets to "true" on screens open to general users
     * ({@code staff_only = false}). Every other client, including Keycloak's own (account console)
     * and any made by hand, counts as staff only: nobody but staff gets an account through it.
     */
    public static final String GENERAL_USERS_ATTRIBUTE = "nutfes.general_users";

    private NutfesClients() {
    }

    public static boolean welcomesGeneralUsers(ClientModel client) {
        return client != null && "true".equals(client.getAttribute(GENERAL_USERS_ATTRIBUTE));
    }
}
