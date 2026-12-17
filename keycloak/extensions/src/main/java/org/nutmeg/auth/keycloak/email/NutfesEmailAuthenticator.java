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
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.RealmModel;
import org.keycloak.models.UserModel;
import org.keycloak.representations.IDToken;
import org.keycloak.sessions.AuthenticationSessionModel;

/**
 * Lets a brokered (Google) login through only for a verified NUTFes address (AUTH-2).
 *
 * <p>Placed first in the first broker login flow, it runs before "Create User If Unique", so a
 * rejected person never gets a Keycloak account. Placed in the post broker login flow, it checks
 * the same on every later login too. Anything unexpected (no brokered identity, a broken pattern)
 * rejects the login rather than letting it through.
 */
public class NutfesEmailAuthenticator implements Authenticator {

    private static final Logger LOG = Logger.getLogger(NutfesEmailAuthenticator.class);

    static final String MISCONFIGURED_MESSAGE_KEY = "nutfesLoginMisconfigured";

    @Override
    public void authenticate(AuthenticationFlowContext context) {
        AuthenticationSessionModel authSession = context.getAuthenticationSession();
        SerializedBrokeredIdentityContext serialized = brokeredIdentity(authSession);
        if (serialized == null) {
            LOG.errorf("%s must run in a first or post broker login flow; rejecting the login",
                    NutfesEmailAuthenticatorFactory.ID);
            reject(context, null, "no_brokered_identity", MISCONFIGURED_MESSAGE_KEY);
            return;
        }

        NutfesEmailPolicy policy;
        try {
            policy = new NutfesEmailPolicy(configuredPattern(context.getAuthenticatorConfig()));
        } catch (PatternSyntaxException e) {
            LOG.errorf(e, "invalid %s in %s config; rejecting the login",
                    NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN, NutfesEmailAuthenticatorFactory.ID);
            reject(context, null, "invalid_email_pattern", MISCONFIGURED_MESSAGE_KEY);
            return;
        }

        BrokeredIdentityContext brokered = serialized.deserialize(context.getSession(), authSession);
        String email = brokered.getEmail();
        NutfesEmailPolicy.Decision decision =
                policy.evaluate(email, brokered.getContextData().get(IDToken.EMAIL_VERIFIED));
        if (decision != NutfesEmailPolicy.Decision.ALLOWED) {
            reject(context, email, decision.reason, decision.messageKey);
            return;
        }
        context.success();
    }

    private static SerializedBrokeredIdentityContext brokeredIdentity(AuthenticationSessionModel authSession) {
        SerializedBrokeredIdentityContext first = SerializedBrokeredIdentityContext.readFromAuthenticationSession(
                authSession, AbstractIdpAuthenticator.BROKERED_CONTEXT_NOTE);
        if (first != null) {
            return first;
        }
        return SerializedBrokeredIdentityContext.readFromAuthenticationSession(
                authSession, PostBrokerLoginConstants.PBL_BROKERED_IDENTITY_CONTEXT);
    }

    private static String configuredPattern(AuthenticatorConfigModel config) {
        if (config == null || config.getConfig() == null) {
            return null;
        }
        return config.getConfig().get(NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN);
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
