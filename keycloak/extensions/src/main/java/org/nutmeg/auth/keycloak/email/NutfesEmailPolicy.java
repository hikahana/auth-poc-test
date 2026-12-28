package org.nutmeg.auth.keycloak.email;

import java.util.regex.Pattern;

/**
 * Decides who may get a Keycloak account, and from which screen (AUTH-2).
 *
 * <p>A staff address (実行委員) matches the pattern. The default pattern is the Firebase PoC's rule
 * ({@code internal/whitelist.Eligible}): any non-empty local part ending in {@code .nutfes} at
 * {@code gmail.com}, ignoring case. Anyone can create such a Gmail address, so this is a coarse
 * filter; administrators disable impostors. Everyone else is a general user (参加団体 and others),
 * who may only get an account through a screen open to general users.
 */
public final class NutfesEmailPolicy {

    public static final String DEFAULT_PATTERN = "^[^@\\s]+\\.nutfes@gmail\\.com$";

    /**
     * What a refused person sees, whatever the reason: only that this address cannot sign in. It
     * must not hint at which addresses are allowed (the reason is in the login event, for
     * administrators).
     */
    public static final String REFUSED_MESSAGE = "nutfesEmailRefused";

    public static final String REGISTRATION_CLOSED_MESSAGE = "nutfesRegistrationClosed";
    public static final String REGISTRATION_USE_GOOGLE_MESSAGE = "nutfesRegistrationUseGoogle";

    /** A login through Google. */
    public enum Decision {
        /** A staff address: may sign in on any screen, and joins the staff group. */
        STAFF("staff", null),
        /** Anyone else Google vouched for, on a screen open to general users. */
        GENERAL("general", null),
        /** Without this check, anyone could claim someone else's address. */
        EMAIL_UNVERIFIED("email_unverified", REFUSED_MESSAGE),
        /** Not a staff address, on a screen for staff only. */
        NOT_NUTFES_EMAIL("not_nutfes_email", REFUSED_MESSAGE);

        /** Same status names as the PoC's /v1/auth/verify, so logs read the same. */
        public final String reason;
        /** Message key in theme-resources/messages; null when allowed. */
        public final String messageKey;

        Decision(String reason, String messageKey) {
            this.reason = reason;
            this.messageKey = messageKey;
        }

        public boolean allowed() {
            return messageKey == null;
        }
    }

    /** A sign-up with an email address and a password. */
    public enum Registration {
        ALLOWED("allowed", null),
        /** The screen is for staff only, so nobody signs up from it. */
        CLOSED_HERE("registration_closed", REGISTRATION_CLOSED_MESSAGE),
        /** Staff always come through Google, never with a password of their own. */
        STAFF_ADDRESS("staff_address", REGISTRATION_USE_GOOGLE_MESSAGE);

        public final String reason;
        public final String messageKey;

        Registration(String reason, String messageKey) {
            this.reason = reason;
            this.messageKey = messageKey;
        }
    }

    private final Pattern pattern;

    /**
     * @param regex the staff address pattern; blank means {@link #DEFAULT_PATTERN}. Always matched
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
     * @param generalUsersWelcome whether the screen the login started from is open to general users
     */
    public Decision evaluate(String email, Object emailVerified, boolean generalUsersWelcome) {
        if (!isTrue(emailVerified)) {
            return Decision.EMAIL_UNVERIFIED;
        }
        if (isStaffAddress(email)) {
            return Decision.STAFF;
        }
        return generalUsersWelcome ? Decision.GENERAL : Decision.NOT_NUTFES_EMAIL;
    }

    /**
     * @param email the address typed into the sign-up form
     * @param generalUsersWelcome whether the screen the sign-up started from is open to general users
     */
    public Registration evaluateRegistration(String email, boolean generalUsersWelcome) {
        if (!generalUsersWelcome) {
            return Registration.CLOSED_HERE;
        }
        if (email != null && isStaffAddress(email.strip())) {
            return Registration.STAFF_ADDRESS;
        }
        return Registration.ALLOWED;
    }

    public boolean isStaffAddress(String email) {
        return email != null && pattern.matcher(email).matches();
    }

    private static boolean isTrue(Object v) {
        if (v instanceof Boolean b) {
            return b;
        }
        return v instanceof String s && s.equalsIgnoreCase("true");
    }
}
