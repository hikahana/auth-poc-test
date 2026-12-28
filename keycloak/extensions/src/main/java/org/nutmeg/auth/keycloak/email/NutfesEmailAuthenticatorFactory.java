package org.nutmeg.auth.keycloak.email;

import java.util.List;
import org.keycloak.Config;
import org.keycloak.authentication.Authenticator;
import org.keycloak.authentication.AuthenticatorFactory;
import org.keycloak.models.AuthenticationExecutionModel.Requirement;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.KeycloakSessionFactory;
import org.keycloak.provider.ProviderConfigProperty;
import org.keycloak.provider.ProviderConfigurationBuilder;

public class NutfesEmailAuthenticatorFactory implements AuthenticatorFactory {

    public static final String ID = "nutfes-email-policy";
    public static final String CONFIG_EMAIL_PATTERN = "emailPattern";
    public static final String CONFIG_STAFF_GROUP = "staffGroup";
    public static final String DEFAULT_STAFF_GROUP = "/実行委員";

    private static final NutfesEmailAuthenticator SINGLETON = new NutfesEmailAuthenticator();

    private static final Requirement[] REQUIREMENT_CHOICES = {Requirement.REQUIRED, Requirement.DISABLED};

    @Override
    public String getId() {
        return ID;
    }

    @Override
    public String getDisplayType() {
        return "NUTFes email policy";
    }

    @Override
    public String getHelpText() {
        return "Lets a brokered login through only with an email the identity provider verified. Before the "
                + "account exists, anyone but staff (the NUTFes address pattern) is refused unless the client is "
                + "open to general users. In the post broker login flow (every login, the first included), staff "
                + "join the staff group. Use it in first and post broker login flows.";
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
                .name(CONFIG_EMAIL_PATTERN)
                .label("Email pattern")
                .helpText("Java regular expression the whole address must match, ignoring case. "
                        + "Blank means " + NutfesEmailPolicy.DEFAULT_PATTERN)
                .type(ProviderConfigProperty.STRING_TYPE)
                .defaultValue(NutfesEmailPolicy.DEFAULT_PATTERN)
                .add()
                .property()
                .name(CONFIG_STAFF_GROUP)
                .label("Staff group")
                .helpText("Path of the group staff join on login; it holds the restricted-access roles of the "
                        + "staff-only clients. Blank means " + DEFAULT_STAFF_GROUP)
                .type(ProviderConfigProperty.STRING_TYPE)
                .defaultValue(DEFAULT_STAFF_GROUP)
                .add()
                .build();
    }

    @Override
    public Authenticator create(KeycloakSession session) {
        return SINGLETON;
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
