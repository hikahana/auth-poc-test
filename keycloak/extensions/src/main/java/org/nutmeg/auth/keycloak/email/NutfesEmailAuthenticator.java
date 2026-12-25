package org.nutmeg.auth.keycloak.email;

import jakarta.ws.rs.core.Response;
import java.util.regex.PatternSyntaxException;
import org.jboss.logging.Logger;
import org.keycloak.authentication.AuthenticationFlowContext;
import org.keycloak.authentication.AuthenticationFlowError;
import org.keycloak.authentication.Authenticator;
import org.keycloak.authentication.authenticators.broker.AbstractIdpAuthenticator;
import org.keycloak.authentication.authenticators.broker.util.PostBrokerLoginConstants;
import org.keycloak.authentication.authenticators.broker.util.SerializedBrokeredIdentityContext;
import org.keycloak.broker.provider.BrokeredIdentityContext;
import org.keycloak.events.Details;
import org.keycloak.models.AuthenticatorConfigModel;
import org.keycloak.models.GroupModel;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.RealmModel;
import org.keycloak.models.UserModel;
import org.keycloak.models.utils.KeycloakModelUtils;
import org.keycloak.representations.IDToken;
import org.keycloak.sessions.AuthenticationSessionModel;

/**
 * The address check of a brokered (Google) login (AUTH-2).
 *
 * <p>First in the first broker login flow, it runs before "Create User If Unique", so it decides
 * who gets an account at all: staff (a verified address matching the pattern) from any screen, and
 * anyone else with a verified address only from a screen open to general users. A person refused
 * here never gets a Keycloak account.
 *
 * <p>In the post broker login flow, on every login through Google including the first, the account
 * exists. Google must still vouch for the address, and staff join the staff group, which is what
 * lets them into staff-only screens. Whether an existing account may use a staff-only screen is
 * not decided here but by keycloak-restrict-client-auth (the group's {@code restricted-access}
 * roles), on every path including single sign-on and token refresh.
 *
 * <p>Anything unexpected (no brokered identity, a broken pattern, a missing group) rejects the
 * login rather than letting it through.
 */
public class NutfesEmailAuthenticator implements Authenticator {

    private static final Logger LOG = Logger.getLogger(NutfesEmailAuthenticator.class);

    static final String MISCONFIGURED_MESSAGE_KEY = "nutfesLoginMisconfigured";

    @Override
    public void authenticate(AuthenticationFlowContext context) {
        AuthenticationSessionModel authSession = context.getAuthenticationSession();
        SerializedBrokeredIdentityContext firstLogin = SerializedBrokeredIdentityContext.readFromAuthenticationSession(
                authSession, AbstractIdpAuthenticator.BROKERED_CONTEXT_NOTE);
        SerializedBrokeredIdentityContext serialized = firstLogin != null ? firstLogin
                : SerializedBrokeredIdentityContext.readFromAuthenticationSession(
                        authSession, PostBrokerLoginConstants.PBL_BROKERED_IDENTITY_CONTEXT);
        if (serialized == null) {
            LOG.errorf("%s must run in a first or post broker login flow; rejecting the login",
                    NutfesEmailAuthenticatorFactory.ID);
            reject(context, null, "no_brokered_identity", MISCONFIGURED_MESSAGE_KEY);
            return;
        }

        AuthenticatorConfigModel config = context.getAuthenticatorConfig();
        NutfesEmailPolicy policy;
        try {
            policy = new NutfesEmailPolicy(configValue(config, NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN));
        } catch (PatternSyntaxException e) {
            LOG.errorf(e, "invalid %s in %s config; rejecting the login",
                    NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN, NutfesEmailAuthenticatorFactory.ID);
            reject(context, null, "invalid_email_pattern", MISCONFIGURED_MESSAGE_KEY);
            return;
        }

        BrokeredIdentityContext brokered = serialized.deserialize(context.getSession(), authSession);
        String email = brokered.getEmail();
        // Before the account exists, the screen decides whether a general user may get one. Once it
        // exists, the screen's own restriction (restrict-client-auth) decides instead.
        boolean generalUsersWelcome = firstLogin == null || NutfesClients.welcomesGeneralUsers(authSession.getClient());
        NutfesEmailPolicy.Decision decision =
                policy.evaluate(email, brokered.getContextData().get(IDToken.EMAIL_VERIFIED), generalUsersWelcome);
        if (!decision.allowed()) {
            reject(context, email, decision.reason, decision.messageKey);
            return;
        }
        if (firstLogin == null && decision == NutfesEmailPolicy.Decision.STAFF && !joinStaffGroup(context, config)) {
            reject(context, email, "staff_group_missing", MISCONFIGURED_MESSAGE_KEY);
            return;
        }
        context.success();
    }

    private static boolean joinStaffGroup(AuthenticationFlowContext context, AuthenticatorConfigModel config) {
        UserModel user = context.getUser();
        String path = configValue(config, NutfesEmailAuthenticatorFactory.CONFIG_STAFF_GROUP);
        if (path == null || path.isBlank()) {
            path = NutfesEmailAuthenticatorFactory.DEFAULT_STAFF_GROUP;
        }
        GroupModel group = KeycloakModelUtils.findGroupByPath(context.getSession(), context.getRealm(), path);
        if (user == null || group == null) {
            LOG.errorf("%s: %s; staff cannot get into staff-only screens. Rejecting the login",
                    NutfesEmailAuthenticatorFactory.ID, user == null ? "no user in the post broker login flow" : "no group " + path);
            return false;
        }
        if (!user.isMemberOf(group)) {
            user.joinGroup(group);
            LOG.infof("%s joined %s (staff address)", user.getUsername(), path);
        }
        return true;
    }

    private static String configValue(AuthenticatorConfigModel config, String key) {
        if (config == null || config.getConfig() == null) {
            return null;
        }
        return config.getConfig().get(key);
    }

    private static void reject(AuthenticationFlowContext context, String email, String reason, String messageKey) {
        if (email != null) {
            context.getEvent().detail(Details.EMAIL, email);
        }
        context.getEvent().detail(Details.REASON, reason);
        Response page = context.form().setError(messageKey).createErrorPage(Response.Status.FORBIDDEN);
        context.failure(AuthenticationFlowError.ACCESS_DENIED, page);
    }

    @Override
    public void action(AuthenticationFlowContext context) {
        // Never shows a form, so there is nothing to submit.
    }

    @Override
    public boolean requiresUser() {
        return false;
    }

    @Override
    public boolean configuredFor(KeycloakSession session, RealmModel realm, UserModel user) {
        return true;
    }

    @Override
    public void setRequiredActions(KeycloakSession session, RealmModel realm, UserModel user) {
    }

    @Override
    public void close() {
    }
}
