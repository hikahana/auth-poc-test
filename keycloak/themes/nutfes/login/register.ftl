<#-- Sign-up of general users, from screens open to them (nutfes-registration-policy refuses the
     rest). With verify_email on, only the email address is asked: Keycloak emails a link, and the
     password is set once it is opened. Names and the rest come from each product, not from here.
     Based on keycloak.v2's register.ftl (Keycloak 26.8.2); compare with it on a Keycloak upgrade. -->
<#import "template.ftl" as layout>
<#import "field.ftl" as field>
<#import "register-commons.ftl" as registerCommons>
<#import "password-validation.ftl" as validator>
<@layout.registrationLayout displayMessage=messagesPerField.exists('global') displayInfo=true; section>
    <#if section = "header">
        ${msg("nutfesRegisterTitle")}
    <#elseif section = "form">
        <p id="nutfes-register-intro" class="instruction nutfes-intro">
            <#if passwordRequired??>${msg("nutfesRegisterIntroPassword")}<#else>${msg("nutfesRegisterIntro")}</#if>
        </p>
        <form id="kc-register-form" class="${properties.kcFormClass!}" action="${url.registrationAction}" method="post" novalidate="novalidate">
            <#assign email = "">
            <#list profile.attributes as attribute>
                <#if attribute.name == "email"><#assign email = attribute.value!""></#if>
            </#list>
            <@field.input name="email" label=msg("email") value=email required=true autocomplete="email" autofocus=true />
            <#if passwordRequired??>
                <@field.password name="password" required=true label=msg("password") autocomplete="new-password" />
                <@field.password name="password-confirm" required=true label=msg("passwordConfirm") autocomplete="new-password" />
            </#if>

            <@registerCommons.termsAcceptance/>

            <#if recaptchaRequired?? && (recaptchaVisible!false)>
                <div class="form-group">
                    <div class="${properties.kcInputWrapperClass!}">
                        <div class="g-recaptcha" data-size="compact" data-sitekey="${recaptchaSiteKey}" data-action="${recaptchaAction}"></div>
                    </div>
                </div>
            </#if>

            <#if recaptchaRequired?? && !(recaptchaVisible!false)>
                <script>
                    function onSubmitRecaptcha(token) {
                        document.getElementById("kc-register-form").requestSubmit();
                    }
                </script>
                <div id="kc-form-buttons" class="${properties.kcFormButtonsClass!}">
                    <button class="${properties.kcButtonClass!} ${properties.kcButtonPrimaryClass!} ${properties.kcButtonBlockClass!} ${properties.kcButtonLargeClass!} g-recaptcha"
                            data-sitekey="${recaptchaSiteKey}" data-callback="onSubmitRecaptcha" data-action="${recaptchaAction}" type="submit" id="kc-submit">
                        <#if passwordRequired??>${msg("doRegister")}<#else>${msg("nutfesRegisterSend")}</#if>
                    </button>
                </div>
            <#else>
                <div id="kc-form-buttons" class="${properties.kcFormButtonsClass!}">
                    <input id="kc-submit" class="${properties.kcButtonClass!} ${properties.kcButtonPrimaryClass!} ${properties.kcButtonBlockClass!} ${properties.kcButtonLargeClass!}" type="submit"
                           value="<#if passwordRequired??>${msg("doRegister")}<#else>${msg("nutfesRegisterSend")}</#if>"/>
                </div>
            </#if>
        </form>

        <#if passwordRequired??>
            <@validator.templates/>
            <@validator.script field="password"/>
        </#if>
    <#elseif section = "info">
        <p id="nutfes-register-google" class="nutfes-hint">${msg("nutfesRegisterGoogleHint")}</p>
        <div id="kc-registration">
            <span><a id="nutfes-back-to-login" href="${url.loginUrl}">${msg("nutfesBackToLogin")}</a></span>
        </div>
        <p id="nutfes-about" class="nutfes-about">${msg("nutfesAbout")}</p>
    </#if>
</@layout.registrationLayout>
