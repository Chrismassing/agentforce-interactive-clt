/**
 * Input/editor DTO for the UPM Account Selector INPUT Custom Lightning Type.
 *
 * Backs the `UpmAccountSelectorInput` LightningTypeBundle (editor.json →
 * c/upmAccountSelectInput). A single instance carries BOTH:
 *   - the candidate lists to RENDER as checkboxes (candidateAccountIds /
 *     candidateAccountNames), seeded by the agent from the prior search, and
 *   - the user's SELECTION written back by the editor LWC (selectedAccountIds /
 *     selectedAccountNames).
 *
 * Referenced by schema.json / agent action I/O as:
 *     "@apexClassType/c__UpmAccountSelection"  (schema lightning:type)
 *     complex_data_type_name: "c__UpmAccountSelectorInput"  (agent action input)
 *
 * Top-level GLOBAL class with @AuraEnabled fields (official Lightning Types —
 * Use Apex guidance), plus @InvocableVariable so it is valid Agent Script I/O.
 */
global with sharing class UpmAccountSelection {

    @AuraEnabled
    @InvocableVariable(
        label='Candidate Account IDs'
        description='Account IDs from the prior search to render as choices, parallel to candidateAccountNames.'
    )
    global List<String> candidateAccountIds;

    @AuraEnabled
    @InvocableVariable(
        label='Candidate Account Names'
        description='Account names from the prior search to render as choices, parallel to candidateAccountIds.'
    )
    global List<String> candidateAccountNames;

    @AuraEnabled
    @InvocableVariable(
        label='Selected Account IDs'
        description='Account IDs the user selected, written back by the editor component.'
    )
    global List<String> selectedAccountIds;

    @AuraEnabled
    @InvocableVariable(
        label='Selected Account Names'
        description='Account names the user selected, written back by the editor component, parallel to selectedAccountIds.'
    )
    global List<String> selectedAccountNames;
}
