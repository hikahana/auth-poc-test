package org.nutmeg.auth.keycloak.email;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.regex.PatternSyntaxException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.nutmeg.auth.keycloak.email.NutfesEmailPolicy.Decision;
import org.nutmeg.auth.keycloak.email.NutfesEmailPolicy.Registration;

class NutfesEmailPolicyTest {

    private final NutfesEmailPolicy policy = new NutfesEmailPolicy(null);

    @ParameterizedTest
    @ValueSource(strings = {
        "22.x.example.nutfes@gmail.com",
        "22.taro.nutfes@gmail.com",
        "22.Taro.NUTFES@Gmail.com",
        // Same as the PoC: the two-digit year is not required.
        "taro.nutfes@gmail.com",
    })
    void staffAddressesGetInFromAnyScreen(String email) {
        assertEquals(Decision.STAFF, policy.evaluate(email, true, false));
        assertEquals(Decision.STAFF, policy.evaluate(email, true, true));
    }

    @ParameterizedTest
    @ValueSource(strings = {
        "taro@gmail.com",
        "nutfes@gmail.com",
        ".nutfes@gmail.com",
        "22.taro.nutfes@googlemail.com",
        "22.taro.nutfes@gmail.com.example.com",
        "22.taro.nutfes@gmail.com\n",
        "22.taro@nutfes.gmail.com",
        "22.taronutfes@gmail.com",
        "a@b.nutfes@gmail.com",
        "22 taro.nutfes@gmail.com",
        "",
    })
    void otherAddressesOnlyFromScreensOpenToGeneralUsers(String email) {
        assertEquals(Decision.NOT_NUTFES_EMAIL, policy.evaluate(email, true, false));
        assertEquals(Decision.GENERAL, policy.evaluate(email, true, true));
    }

    @Test
    void missingEmail() {
        assertEquals(Decision.NOT_NUTFES_EMAIL, policy.evaluate(null, true, false));
        assertEquals(Decision.GENERAL, policy.evaluate(null, true, true));
    }

    @Test
    void unverifiedEmailIsRefusedEverywhere() {
        for (boolean open : new boolean[] {false, true}) {
            assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", false, open));
            assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", null, open));
            assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", "false", open));
            assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", 1, open));
            assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("taro@gmail.com", false, open));
        }
    }

    @Test
    void acceptsVerifiedAsString() {
        assertEquals(Decision.STAFF, policy.evaluate("22.taro.nutfes@gmail.com", "true", false));
    }

    @Test
    void onlyRefusalsCarryAMessage() {
        for (Decision d : Decision.values()) {
            assertEquals(d == Decision.STAFF || d == Decision.GENERAL, d.allowed(), d.name());
        }
    }

    @Test
    void signUpOnlyFromScreensOpenToGeneralUsers() {
        assertEquals(Registration.CLOSED_HERE, policy.evaluateRegistration("someone@example.org", false));
        assertEquals(Registration.CLOSED_HERE, policy.evaluateRegistration("22.taro.nutfes@gmail.com", false));
        assertEquals(Registration.CLOSED_HERE, policy.evaluateRegistration(null, false));
        assertEquals(Registration.ALLOWED, policy.evaluateRegistration("someone@example.org", true));
        // The form validates the address itself; this check only keeps staff out.
        assertEquals(Registration.ALLOWED, policy.evaluateRegistration(null, true));
    }

    @ParameterizedTest
    @ValueSource(strings = {"22.taro.nutfes@gmail.com", "22.Taro.NUTFES@Gmail.com", " 22.taro.nutfes@gmail.com "})
    void staffSignInWithGoogleInsteadOfSigningUp(String email) {
        assertEquals(Registration.STAFF_ADDRESS, policy.evaluateRegistration(email, true));
    }

    @Test
    void customPatternMatchesWholeAddress() {
        NutfesEmailPolicy twoDigitYear = new NutfesEmailPolicy("\\d{2}\\.[^@\\s]+\\.nutfes@gmail\\.com");
        assertEquals(Decision.STAFF, twoDigitYear.evaluate("22.taro.nutfes@gmail.com", true, false));
        assertEquals(Decision.NOT_NUTFES_EMAIL, twoDigitYear.evaluate("taro.nutfes@gmail.com", true, false));
        assertEquals(Decision.NOT_NUTFES_EMAIL, twoDigitYear.evaluate("x22.taro.nutfes@gmail.com", true, false));
    }

    @Test
    void blankPatternMeansDefault() {
        assertEquals(Decision.STAFF, new NutfesEmailPolicy("  ").evaluate("taro.nutfes@gmail.com", true, false));
    }

    @Test
    void invalidPatternFails() {
        assertThrows(PatternSyntaxException.class, () -> new NutfesEmailPolicy("("));
    }
}
