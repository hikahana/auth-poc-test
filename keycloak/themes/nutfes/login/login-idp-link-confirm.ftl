<#-- Google login of someone who already signed up with this address and a password. The account
     is linked only after Keycloak emails the address and the link is opened (flows.tf), so this page
     only explains that and sends the mail. keycloak.v2's "review profile" button is left out: the
     first broker login flow has no review step, so it would only bring back this page. -->
<#import "template.ftl" as layout>
<#import "buttons.ftl" as buttons>
<@layout.registrationLayout displayMessage=false displayInfo=true; section>
    <#if section = "header">
        ${msg("confirmLinkIdpTitle")}
    <#elseif section = "form">
        <p id="nutfes-link-intro" class="instruction nutfes-intro">${msg("nutfesLinkIntro", idpDisplayName)}</p>
        <form id="kc-register-form" class="${properties.kcFormClass!}" action="${url.loginAction}" method="post">
            <@buttons.actionGroup>
                <@buttons.button name="submitAction" id="linkAccount" value="linkAccount" label="nutfesLinkSend"/>
            </@buttons.actionGroup>
        </form>
    <#elseif section = "info">
        <p id="nutfes-about" class="nutfes-about">${msg("nutfesAbout")}</p>
    </#if>
</@layout.registrationLayout>
