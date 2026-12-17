package org.nutmeg.auth.keycloak.email;

import java.util.regex.Pattern;

/**
 * Decides whether an address Google vouched for may sign in (AUTH-2).
 *
 * <p>The default pattern is the Firebase PoC's rule ({@code internal/whitelist.Eligible}): any
 * non-empty local part ending in {@code .nutfes} at {@code gmail.com}, ignoring case. Anyone can
 * create such a Gmail address, so this is a coarse filter; administrators disable impostors.
 */
public final class NutfesEmailPolicy {

    public static final String DEFAULT_PATTERN = "^[^@\\s]+\\.nutfes@gmail\\.com$";

    /**
     * What a refused person sees, whatever the reason: only that this address cannot sign in. It
     * must not hint at which addresses are allowed (the reason is in the login event, for
     * administrators).
     */
    public static final String REFUSED_MESSAGE = "nutfesEmailRefused";

    public enum Decision {
        ALLOWED("allowed", null),
        /** Without this check, anyone could claim someone else's NUTFes address. */
        EMAIL_UNVERIFIED("email_unverified", REFUSED_MESSAGE),
        NOT_NUTFES_EMAIL("not_nutfes_email", REFUSED_MESSAGE);

        /** Same status names as the PoC's /v1/auth/verify, so logs read the same. */
        public final String reason;
        /** Message key in theme-resources/messages. */
        public final String messageKey;

        Decision(String reason, String messageKey) {
            this.reason = reason;
            this.messageKey = messageKey;
        }
    }

    private final Pattern pattern;

    /**
     * @param regex the address pattern; blank means {@link #DEFAULT_PATTERN}. Always matched
     *     against the whole address, ignoring case.
     * @throws java.util.regex.PatternSyntaxException if the configured pattern is invalid
     */
    public NutfesEmailPolicy(String regex) {
        String r = regex == null || regex.isBlank() ? DEFAULT_PATTERN : regex;
        this.pattern = Pattern.compile(r, Pattern.CASE_INSENSITIVE);
    }

    /**
     * @param emailVerified the upstream IdP's {@code email_verified} claim as Keycloak stored it
     *     (a Boolean, or a String after some serializations); anything but true is unverified.
     */
    public Decision evaluate(String email, Object emailVerified) {
        if (!isTrue(emailVerified)) {
            return Decision.EMAIL_UNVERIFIED;
        }
        if (email == null || !pattern.matcher(email).matches()) {
            return Decision.NOT_NUTFES_EMAIL;
        }
        return Decision.ALLOWED;
    }

    private static boolean isTrue(Object v) {
        if (v instanceof Boolean b) {
            return b;
        }
        return v instanceof String s && s.equalsIgnoreCase("true");
    }
}
