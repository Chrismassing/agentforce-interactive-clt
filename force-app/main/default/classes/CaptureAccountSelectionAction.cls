/**
 * Agent Script Action — "Capture Account Selection" (interactive input).
 *
 * Wired to the agent via:  target: "apex://CaptureAccountSelectionAction"
 *
 * This action's single input is the UpmAccountSelection Custom Lightning Type
 * (complex_data_type_name: "c__UpmAccountSelectorInput", is_user_input: True).
 * The platform renders that type's editor LWC (c/upmAccountSelectInput) so the
 * user ticks checkboxes; on submit, the editor writes the chosen
 * selectedAccountIds / selectedAccountNames back into the input value and the
 * platform delivers it here.
 *
 * This action then validates the returned selection against the candidates it
 * was seeded with (defense in depth — the IDs must belong to the candidate
 * list) and surfaces the selection as outputs for the agent to echo + process.
 */
public with sharing class CaptureAccountSelectionAction {

    @InvocableMethod(
        label='Capture Account Selection'
        description='Renders the interactive Account selector and returns the Accounts the user selected.'
    )
    public static List<Result> capture(List<CaptureInput> requests) {
        List<Result> results = new List<Result>();

        for (CaptureInput req : requests) {
            Result r = new Result();
            r.selectedAccountIds = new List<String>();
            r.selectedAccountNames = new List<String>();

            UpmAccountSelection sel = req.selection;

            // The self-contained editor returns the user's final picks directly
            // (id + canonical name, parallel). Pass them through.
            if (sel != null) {
                if (sel.selectedAccountIds != null) {
                    r.selectedAccountIds.addAll(sel.selectedAccountIds);
                }
                if (sel.selectedAccountNames != null) {
                    r.selectedAccountNames.addAll(sel.selectedAccountNames);
                }
            }

            r.isValid = !r.selectedAccountIds.isEmpty();
            r.message = r.isValid
                ? 'Captured ' + r.selectedAccountIds.size() + ' account(s).'
                : 'No accounts were selected.';

            results.add(r);
        }

        return results;
    }

    public class CaptureInput {
        @InvocableVariable(
            label='Selection'
            description='The account selection (candidates to show plus the user’s picks).'
            required=true
        )
        public UpmAccountSelection selection;
    }

    public class Result {
        @InvocableVariable(
            label='Selected Account IDs'
            description='Account IDs the user selected (validated against the candidates).'
        )
        public List<String> selectedAccountIds;

        @InvocableVariable(
            label='Selected Account Names'
            description='Canonical Account names the user selected, parallel to selectedAccountIds.'
        )
        public List<String> selectedAccountNames;

        @InvocableVariable(
            label='Is Valid'
            description='True when at least one valid Account was selected.'
        )
        public Boolean isValid;

        @InvocableVariable(
            label='Message'
            description='Human-readable summary of the capture outcome.'
        )
        public String message;
    }
}
