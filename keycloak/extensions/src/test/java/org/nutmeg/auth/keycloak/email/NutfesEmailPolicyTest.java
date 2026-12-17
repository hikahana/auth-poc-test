package org.nutmeg.auth.keycloak.email;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.regex.PatternSyntaxException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.nutmeg.auth.keycloak.email.NutfesEmailPolicy.Decision;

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
    void allowsVerifiedNutfesAddresses(String email) {
        assertEquals(Decision.ALLOWED, policy.evaluate(email, true));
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
    void rejectsOtherAddresses(String email) {
        assertEquals(Decision.NOT_NUTFES_EMAIL, policy.evaluate(email, true));
    }

    @Test
    void rejectsMissingEmail() {
        assertEquals(Decision.NOT_NUTFES_EMAIL, policy.evaluate(null, true));
    }

    @Test
    void rejectsUnverifiedEmail() {
        assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", false));
        assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", null));
        assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", "false"));
        assertEquals(Decision.EMAIL_UNVERIFIED, policy.evaluate("22.taro.nutfes@gmail.com", 1));
    }

    @Test
    void acceptsVerifiedAsString() {
        assertEquals(Decision.ALLOWED, policy.evaluate("22.taro.nutfes@gmail.com", "true"));
    }

    @Test
    void customPatternMatchesWholeAddress() {
        NutfesEmailPolicy twoDigitYear = new NutfesEmailPolicy("\\d{2}\\.[^@\\s]+\\.nutfes@gmail\\.com");
        assertEquals(Decision.ALLOWED, twoDigitYear.evaluate("22.taro.nutfes@gmail.com", true));
        assertEquals(Decision.NOT_NUTFES_EMAIL, twoDigitYear.evaluate("taro.nutfes@gmail.com", true));
        assertEquals(Decision.NOT_NUTFES_EMAIL, twoDigitYear.evaluate("x22.taro.nutfes@gmail.com", true));
    }

    @Test
    void blankPatternMeansDefault() {
        assertEquals(Decision.ALLOWED, new NutfesEmailPolicy("  ").evaluate("taro.nutfes@gmail.com", true));
    }

    @Test
    void invalidPatternFails() {
        assertThrows(PatternSyntaxException.class, () -> new NutfesEmailPolicy("("));
    }
}
