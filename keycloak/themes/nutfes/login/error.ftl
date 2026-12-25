<#-- The error page (refused address, disabled account, broken login). Never says which
     addresses may log in (AUTH-2). Leads back to the product's home when the client has one. -->
<#import "template.ftl" as layout>
<@layout.registrationLayout displayMessage=false; section>
    <#if section = "header">
        ${msg("nutfesErrorTitle")}
    <#elseif section = "form">
        <div id="kc-error-message">
            <p class="instruction">${kcSanitize(message.summary)?no_esc}</p>
            <#if traceId??>
                <p class="instruction" id="traceId">${msg("traceIdSupportMessage", traceId)}</p>
            </#if>
            <#if skipLink??>
            <#else>
                <#if client?? && client.baseUrl?has_content>
                    <p class="nutfes-back">
                        <a id="backToApplication" class="${properties.kcButtonPrimaryClass!} ${properties.kcButtonBlockClass!}"
                           href="${client.baseUrl}"><#if (client.name!'')?has_content>${msg("nutfesBackTo", advancedMsg(client.name))}<#else>${msg("backToApplication")}</#if></a>
                    </p>
                </#if>
            </#if>
            <p id="nutfes-about" class="nutfes-about">${msg("nutfesAbout")}</p>
        </div>
    </#if>
</@layout.registrationLayout>
