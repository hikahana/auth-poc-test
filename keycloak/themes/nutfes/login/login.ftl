<#-- The login page of screens open to general users (staff-only screens go straight to Google and
     never show it): "Google でログイン" first, then an email address and a password, and sign-up.
     Based on keycloak.v2's login.ftl (Keycloak 26.8.2); compare with it on a Keycloak upgrade. -->
<#import "template.ftl" as layout>
<#import "field.ftl" as field>
<#import "buttons.ftl" as buttons>
<#import "passkeys.ftl" as passkeys>
<@layout.registrationLayout displayMessage=!messagesPerField.existsError('username','password') displayInfo=true; section>
    <#if section = "header">
        ${msg("nutfesLoginTitle")}
    <#elseif section = "form">
        <div id="kc-form">
          <div id="kc-form-wrapper">
            <#if social.providers?? && social.providers?has_content>
                <ul id="nutfes-social" class="nutfes-social">
                    <#list social.providers as p>
                        <li>
                            <a id="social-${p.alias}" class="nutfes-social-button" data-once-link href="${p.loginUrl}">
                                <#if p.alias == "google" || p.providerId == "google">
                                    <img src="${url.resourcesPath}/img/social/google.svg" aria-hidden="true" alt="">
                                </#if>
                                <span>${msg("nutfesSignInWith", p.displayName!)}</span>
                            </a>
                        </li>
                    </#list>
                </ul>
                <#if realm.password>
                    <div class="nutfes-divider" role="separator"><span>${msg("nutfesOrPassword")}</span></div>
                </#if>
            </#if>
            <#if realm.password>
                <form id="kc-form-login" class="${properties.kcFormClass!}" onsubmit="login.disabled = true; return true;" action="${url.loginAction}" method="post" novalidate="novalidate">
                    <#if !usernameHidden??>
                        <#assign label>
                            <#if !realm.loginWithEmailAllowed>${msg("username")}<#elseif !realm.registrationEmailAsUsername>${msg("usernameOrEmail")}<#else>${msg("email")}</#if>
                        </#assign>
                        <@field.input name="username" label=label error=messagesPerField.getFirstError('username','password')
                            autocomplete="${(enableWebAuthnConditionalUI?has_content)?then('username webauthn', 'username')}" value=login.username!'' />
                        <@field.password name="password" label=msg("password") error="" forgotPassword=realm.resetPasswordAllowed autofocus=usernameHidden?? autocomplete="current-password"/>
                    <#else>
                        <@field.password name="password" label=msg("password") forgotPassword=realm.resetPasswordAllowed autofocus=usernameHidden?? autocomplete="current-password"/>
                    </#if>

                    <input type="hidden" id="id-hidden-input" name="credentialId" <#if auth.selectedCredential?has_content>value="${auth.selectedCredential}"</#if>/>
                    <@buttons.loginButton />
                </form>
            </#if>
          </div>
        </div>
        <@passkeys.conditionalUIData />
    <#elseif section = "info">
        <#if realm.password && realm.registrationAllowed && !registrationDisabled??>
            <div id="kc-registration-container">
                <div id="kc-registration">
                    <span>${msg("nutfesNoAccount")} <a id="nutfes-register" href="${url.registrationUrl}">${msg("nutfesRegisterLink")}</a></span>
                </div>
            </div>
        </#if>
        <p id="nutfes-about" class="nutfes-about">${msg("nutfesAbout")}</p>
    </#if>
</@layout.registrationLayout>
