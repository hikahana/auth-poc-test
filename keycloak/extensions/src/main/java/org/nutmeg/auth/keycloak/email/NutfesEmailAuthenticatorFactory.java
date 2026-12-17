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
        return "Rejects a brokered login unless the identity provider verified the email and it matches the "
                + "NUTFes address pattern. Use it in first and post broker login flows.";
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
