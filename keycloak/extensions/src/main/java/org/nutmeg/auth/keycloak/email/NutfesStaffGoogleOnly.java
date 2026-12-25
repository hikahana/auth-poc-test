package org.nutmeg.auth.keycloak.email;

import java.util.List;
import java.util.regex.PatternSyntaxException;
import org.jboss.logging.Logger;
import org.keycloak.Config;
import org.keycloak.authentication.AuthenticationFlowContext;
import org.keycloak.authentication.Authenticator;
import org.keycloak.authentication.AuthenticatorFactory;
import org.keycloak.authentication.authenticators.browser.AbstractUsernameFormAuthenticator;
import org.keycloak.events.Details;
import org.keycloak.models.AuthenticationExecutionModel.Requirement;
import org.keycloak.models.AuthenticatorConfigModel;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.KeycloakSessionFactory;
import org.keycloak.models.RealmModel;
import org.keycloak.models.UserModel;
import org.keycloak.models.utils.FormMessage;
import org.keycloak.provider.ProviderConfigProperty;
import org.keycloak.provider.ProviderConfigurationBuilder;

/**
 * Staff sign in through Google only (AUTH-1), also on screens open to general users, whose login
 * page has a password form and "forgot password".
 *
 * <p>After the password form, and after the password reset form has looked up the address, a staff
 * address goes back to the login page with "use Google": no login with a password, and no reset
 * mail, which would let staff set a password and sign in without Google. The reset form gets the
 * same answer whether or not the account exists, so it tells nobody who has one.
 */
public class NutfesStaffGoogleOnly implements Authenticator, AuthenticatorFactory {

    public static final String ID = "nutfes-staff-google-only";

    static final String USE_GOOGLE_MESSAGE = "nutfesStaffUseGoogle";

    private static final Logger LOG = Logger.getLogger(NutfesStaffGoogleOnly.class);

    private static final Requirement[] REQUIREMENT_CHOICES = {Requirement.REQUIRED, Requirement.DISABLED};

    @Override
    public void authenticate(AuthenticationFlowContext context) {
        NutfesEmailPolicy policy;
        try {
            policy = new NutfesEmailPolicy(configuredPattern(context.getAuthenticatorConfig()));
        } catch (PatternSyntaxException e) {
            LOG.errorf(e, "invalid %s in %s config; stopping the login",
                    NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN, ID);
            context.getEvent().detail(Details.REASON, "invalid_email_pattern");
            context.forkWithErrorMessage(new FormMessage(NutfesEmailAuthenticator.MISCONFIGURED_MESSAGE_KEY));
            return;
        }

        // The password form leaves the account; the reset form leaves the address typed, and the
        // account only if one exists.
        UserModel user = context.getUser();
        String email = user != null ? user.getEmail()
                : context.getAuthenticationSession().getAuthNote(AbstractUsernameFormAuthenticator.ATTEMPTED_USERNAME);
        if (email != null && policy.isStaffAddress(email.strip())) {
            context.getEvent().detail(Details.EMAIL, email).detail(Details.REASON, "staff_use_google");
            context.clearUser();
            context.forkWithErrorMessage(new FormMessage(USE_GOOGLE_MESSAGE));
            return;
        }
        context.success();
    }

    private static String configuredPattern(AuthenticatorConfigModel config) {
        if (config == null || config.getConfig() == null) {
            return null;
        }
        return config.getConfig().get(NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN);
    }

    @Override
    public void action(AuthenticationFlowContext context) {
        // Never shows a form, so there is nothing to submit.
    }

    @Override
    public boolean requiresUser() {
        // In the reset flow there is no account when the address is unknown.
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
    public String getId() {
        return ID;
    }

    @Override
    public String getDisplayType() {
        return "NUTFes staff use Google";
    }

    @Override
    public String getHelpText() {
        return "Sends a staff address (the NUTFes address pattern) back to the login page with \"use Google\". "
                + "Put it after the password form of a browser flow, and after the user choice of the reset credentials flow.";
    }

    @Override
    public String getReferenceCategory() {
        return null;
    }

    @Override
    public boolean isConfigurable() {
        return true;
    }

    @Override
    public Requirement[] getRequirementChoices() {
        return REQUIREMENT_CHOICES;
    }

    @Override
    public boolean isUserSetupAllowed() {
        return false;
    }

    @Override
    public List<ProviderConfigProperty> getConfigProperties() {
        return ProviderConfigurationBuilder.create()
                .property()
                .name(NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN)
                .label("Email pattern")
                .helpText("The staff address pattern, the same as the NUTFes email policy's. Blank means "
                        + NutfesEmailPolicy.DEFAULT_PATTERN)
                .type(ProviderConfigProperty.STRING_TYPE)
                .defaultValue(NutfesEmailPolicy.DEFAULT_PATTERN)
                .add()
                .build();
    }

    @Override
    public Authenticator create(KeycloakSession session) {
        return this;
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
