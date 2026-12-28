package org.nutmeg.auth.keycloak.email;

import jakarta.ws.rs.core.MultivaluedMap;
import java.util.List;
import java.util.regex.PatternSyntaxException;
import org.jboss.logging.Logger;
import org.keycloak.Config;
import org.keycloak.authentication.FormAction;
import org.keycloak.authentication.FormActionFactory;
import org.keycloak.authentication.FormContext;
import org.keycloak.authentication.ValidationContext;
import org.keycloak.events.Details;
import org.keycloak.events.Errors;
import org.keycloak.forms.login.LoginFormsProvider;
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
 * The address check of a sign-up with an email address and a password, in the registration form.
 *
 * <p>Validation runs before "Registration User Profile Creation" creates anyone, so a refused
 * sign-up leaves no account. Refused are a sign-up from a screen that is not open to general users
 * (the registration endpoint can be reached with any client, not only through the login page), and
 * a staff address: staff always come through Google.
 */
public class NutfesRegistrationPolicy implements FormAction, FormActionFactory {

    public static final String ID = "nutfes-registration-policy";

    private static final Logger LOG = Logger.getLogger(NutfesRegistrationPolicy.class);

    private static final Requirement[] REQUIREMENT_CHOICES = {Requirement.REQUIRED, Requirement.DISABLED};

    @Override
    public void validate(ValidationContext context) {
        MultivaluedMap<String, String> formData = context.getHttpRequest().getDecodedFormParameters();
        NutfesEmailPolicy policy;
        try {
            policy = new NutfesEmailPolicy(configuredPattern(context.getAuthenticatorConfig()));
        } catch (PatternSyntaxException e) {
            LOG.errorf(e, "invalid %s in %s config; refusing the sign-up",
                    NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN, ID);
            refuse(context, formData, null, "invalid_email_pattern", null, NutfesEmailAuthenticator.MISCONFIGURED_MESSAGE_KEY);
            return;
        }

        String email = formData.getFirst(UserModel.EMAIL);
        boolean generalUsersWelcome = NutfesClients.welcomesGeneralUsers(context.getAuthenticationSession().getClient());
        NutfesEmailPolicy.Registration decision = policy.evaluateRegistration(email, generalUsersWelcome);
        switch (decision) {
            case ALLOWED -> context.success();
            case CLOSED_HERE -> refuse(context, formData, email, decision.reason, null, decision.messageKey);
            case STAFF_ADDRESS -> refuse(context, formData, email, decision.reason, UserModel.EMAIL, decision.messageKey);
        }
    }

    private static void refuse(ValidationContext context, MultivaluedMap<String, String> formData, String email,
            String reason, String field, String messageKey) {
        if (email != null) {
            context.getEvent().detail(Details.EMAIL, email);
        }
        context.getEvent().detail(Details.REASON, reason);
        context.error(Errors.INVALID_REGISTRATION);
        // A null field shows the message above the form instead of under a field.
        context.validationError(formData, List.of(new FormMessage(field, messageKey)));
    }

    private static String configuredPattern(AuthenticatorConfigModel config) {
        if (config == null || config.getConfig() == null) {
            return null;
        }
        return config.getConfig().get(NutfesEmailAuthenticatorFactory.CONFIG_EMAIL_PATTERN);
    }

    @Override
    public void buildPage(FormContext context, LoginFormsProvider form) {
    }

    @Override
    public void success(FormContext context) {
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
    public String getId() {
        return ID;
    }

    @Override
    public String getDisplayType() {
        return "NUTFes registration policy";
    }

    @Override
    public String getHelpText() {
        return "Refuses a sign-up from a client that is not open to general users, and a sign-up with a staff "
                + "address (the NUTFes address pattern; staff log in through Google). Put it in the registration form.";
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
    public FormAction create(KeycloakSession session) {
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
