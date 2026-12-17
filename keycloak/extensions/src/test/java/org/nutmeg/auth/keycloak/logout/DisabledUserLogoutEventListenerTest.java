package org.nutmeg.auth.keycloak.logout;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import org.junit.jupiter.api.Test;
import org.keycloak.events.admin.OperationType;
import org.keycloak.events.admin.ResourceType;

class DisabledUserLogoutEventListenerTest {

    private static final String ID = "0b7c1d2e-0000-4000-8000-000000000001";

    @Test
    void picksTheUpdatedUser() {
        assertEquals(ID, DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.UPDATE, "users/" + ID));
    }

    @Test
    void ignoresOtherEvents() {
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.CREATE, "users/" + ID));
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.ACTION, "users/" + ID));
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.CLIENT, OperationType.UPDATE, "clients/" + ID));
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.UPDATE, "users/" + ID + "/reset-password"));
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.UPDATE, "users/"));
        assertNull(DisabledUserLogoutEventListener.updatedUserId(ResourceType.USER, OperationType.UPDATE, null));
    }
}
