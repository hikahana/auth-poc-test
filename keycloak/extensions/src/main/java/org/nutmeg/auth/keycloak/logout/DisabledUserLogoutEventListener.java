package org.nutmeg.auth.keycloak.logout;

import java.util.List;
import org.jboss.logging.Logger;
import org.keycloak.common.util.Time;
import org.keycloak.events.Event;
import org.keycloak.events.EventListenerProvider;
import org.keycloak.events.admin.AdminEvent;
import org.keycloak.events.admin.OperationType;
import org.keycloak.events.admin.ResourceType;
import org.keycloak.models.KeycloakContext;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.RealmModel;
import org.keycloak.models.UserModel;
import org.keycloak.models.UserSessionModel;
import org.keycloak.services.managers.AuthenticationManager;

/**
 * Ends every session of a user the moment an administrator disables them (AUTH-4).
 *
 * <p>Keycloak on its own only refuses a disabled user's next login and token refresh; their
 * sessions stay until they expire, and products are never told. This does what the admin
 * console's "Sign out" does, right after the update that disabled the user: it revokes tokens
 * issued so far, ends each session with a back-channel logout to every product that registered a
 * back-channel logout URL, and drops offline sessions.
 *
 * <p>Keycloak calls admin event listeners synchronously inside the admin request, before it
 * commits, so this sees the user already disabled and its changes commit together with the
 * update.
 */
public class DisabledUserLogoutEventListener implements EventListenerProvider {

    private static final Logger LOG = Logger.getLogger(DisabledUserLogoutEventListener.class);

    private final KeycloakSession session;

    public DisabledUserLogoutEventListener(KeycloakSession session) {
        this.session = session;
    }

    @Override
    public void onEvent(Event event) {
    }

    @Override
    public void onEvent(AdminEvent event, boolean includeRepresentation) {
        String userId = updatedUserId(event.getResourceType(), event.getOperationType(), event.getResourcePath());
        if (userId == null) {
            return;
        }
        RealmModel realm = session.realms().getRealm(event.getRealmId());
        if (realm == null) {
            return;
        }
        UserModel user = session.users().getUserById(realm, userId);
        if (user == null || user.isEnabled()) {
            return;
        }
        logOut(realm, user);
    }

    private void logOut(RealmModel realm, UserModel user) {
        // Tokens issued before now fail introspection and refresh even if a session outlives this.
        session.users().setNotBeforeForUser(realm, user, Time.currentTime());

        KeycloakContext ctx = session.getContext();
        // Collect first: backchannelLogout removes sessions while we iterate.
        List<UserSessionModel> sessions = session.sessions().getUserSessionsStream(realm, user).toList();
        for (UserSessionModel userSession : sessions) {
            AuthenticationManager.backchannelLogout(session, realm, userSession,
                    ctx.getUri(), ctx.getConnection(), ctx.getRequestHeaders(), true);
        }
        List<UserSessionModel> offline = session.sessions().getOfflineUserSessionsStream(realm, user).toList();
        for (UserSessionModel offlineSession : offline) {
            session.sessions().removeOfflineUserSession(realm, offlineSession);
        }
        LOG.infof("user %s in realm %s was disabled: ended %d session(s) and %d offline session(s)",
                user.getId(), realm.getName(), sessions.size(), offline.size());
    }

    /**
     * The user an admin event updated, or null if it is not a plain user update. Sub-resources
     * such as {@code users/<id>/reset-password} are other operations and are ignored.
     */
    static String updatedUserId(ResourceType type, OperationType op, String resourcePath) {
        if (type != ResourceType.USER || op != OperationType.UPDATE || resourcePath == null) {
            return null;
        }
        String prefix = "users/";
        if (!resourcePath.startsWith(prefix)) {
            return null;
        }
        String id = resourcePath.substring(prefix.length());
        if (id.isEmpty() || id.contains("/")) {
            return null;
        }
        return id;
    }

    @Override
    public void close() {
    }
}
