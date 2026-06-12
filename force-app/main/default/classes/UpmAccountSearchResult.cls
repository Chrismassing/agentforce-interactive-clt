/**
 * Renderer DTO for the UPM Account Selector Custom Lightning Type.
 *
 * This is the SINGLE complex object that SearchAccountsAction emits as its
 * action output and that the CLT binds to. Its shape drives the CLT schema.
 *
 * Referenced by the CLT schema.json and the agent action output as:
 *     "@apexClassType/c__UpmAccountSearchResult"
 *
 * DESIGN DECISION (revisitable — see plan DECISION LOG):
 *   Per the official "Lightning Types — Use Apex" guide, a renderable custom
 *   Lightning type Apex class must be a TOP-LEVEL, GLOBAL class (not an inner
 *   class) with @AuraEnabled fields. We follow that over the local skill's
 *   inner-class convention. If the renderer fails to bind in preview, the
 *   fallback is to make this an inner class of SearchAccountsAction and use
 *   "@apexClassType/c__SearchAccountsAction$UpmAccountSearchResult".
 *
 *   @AuraEnabled  -> required for the LWC renderer to read the fields.
 *   @InvocableVariable -> keeps the class valid as Agent Script action I/O.
 */
global with sharing class UpmAccountSearchResult {

    @AuraEnabled
    @InvocableVariable(
        label='Account IDs'
        description='IDs of the matching Accounts, parallel to accountNames.'
    )
    global List<String> accountIds;

    @AuraEnabled
    @InvocableVariable(
        label='Account Names'
        description='Names of the matching Accounts, parallel to accountIds.'
    )
    global List<String> accountNames;

    @AuraEnabled
    @InvocableVariable(
        label='Search String'
        description='Echo of the search string the user provided, for UX context.'
    )
    global String searchString;
}
