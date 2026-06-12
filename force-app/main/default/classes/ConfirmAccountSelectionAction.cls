/**
 * Agent Script Action — "Confirm Account Selection" (validated capture).
 *
 * Wired to the agent via:  target: "apex://ConfirmAccountSelectionAction"
 *
 * Purpose: deterministically resolve the Accounts the user said they want
 * (by name) back into Account IDs, WITHOUT relying on the LLM to slot-fill
 * raw IDs and without depending on the Custom Lightning Type's valuechange
 * event reaching the agent (no documented inbound path for that today).
 *
 * The agent passes:
 *   - candidateAccountIds / candidateAccountNames : the parallel lists that
 *     Search Accounts returned (held in agent variables), and
 *   - selectedAccountNames : the names the user picked this turn.
 *
 * This class matches selectedAccountNames against candidateAccountNames
 * (case-insensitive, trimmed) and returns the resolved selectedAccountIds
 * plus an isValid flag the agent uses to gate the downstream process action.
 */
public with sharing class ConfirmAccountSelectionAction {

    @InvocableMethod(
        label='Confirm Account Selection'
        description='Resolves the Account names the user selected into Account IDs, using the candidate lists from the prior search.'
    )
    public static List<Result> confirm(List<ConfirmInput> requests) {
        List<Result> results = new List<Result>();

        for (ConfirmInput req : requests) {
            Result r = new Result();
            r.selectedAccountIds = new List<String>();
            r.selectedAccountNames = new List<String>();

            List<String> candIds = req.candidateAccountIds == null
                ? new List<String>() : req.candidateAccountIds;
            List<String> candNames = req.candidateAccountNames == null
                ? new List<String>() : req.candidateAccountNames;
            List<String> picked = req.selectedAccountNames == null
                ? new List<String>() : req.selectedAccountNames;

            // Build a normalized name -> {id, canonicalName} map from the
            // candidate lists, so we echo back the EXACT name from the search
            // results rather than whatever casing/spelling the user typed.
            Map<String, String> idByName = new Map<String, String>();
            Map<String, String> canonNameByName = new Map<String, String>();
            Integer count = Math.min(candIds.size(), candNames.size());
            for (Integer i = 0; i < count; i++) {
                if (String.isNotBlank(candNames[i])) {
                    String key = candNames[i].trim().toLowerCase();
                    idByName.put(key, candIds[i]);
                    canonNameByName.put(key, candNames[i]);
                }
            }

            // Resolve each picked name to its candidate id + canonical name.
            Set<String> seen = new Set<String>();
            for (String name : picked) {
                if (String.isBlank(name)) {
                    continue;
                }
                String key = name.trim().toLowerCase();
                if (idByName.containsKey(key) && !seen.contains(key)) {
                    r.selectedAccountIds.add(idByName.get(key));
                    r.selectedAccountNames.add(canonNameByName.get(key));
                    seen.add(key);
                }
            }

            r.isValid = !r.selectedAccountIds.isEmpty();
            r.message = r.isValid
                ? 'Resolved ' + r.selectedAccountIds.size() + ' account(s).'
                : 'No matching accounts found in the search results for the selected names.';

            results.add(r);
        }

        return results;
    }

    public class ConfirmInput {
        @InvocableVariable(
            label='Candidate Account IDs'
            description='Account IDs from the prior search, parallel to candidateAccountNames.'
        )
        public List<String> candidateAccountIds;

        @InvocableVariable(
            label='Candidate Account Names'
            description='Account names from the prior search, parallel to candidateAccountIds.'
        )
        public List<String> candidateAccountNames;

        @InvocableVariable(
            label='Selected Account Names'
            description='The Account names the user chose to process.'
        )
        public List<String> selectedAccountNames;
    }

    public class Result {
        @InvocableVariable(
            label='Selected Account IDs'
            description='Account IDs resolved from the selected names.'
        )
        public List<String> selectedAccountIds;

        @InvocableVariable(
            label='Selected Account Names'
            description='Canonical Account names (from the search results) resolved from the selected names, parallel to selectedAccountIds.'
        )
        public List<String> selectedAccountNames;

        @InvocableVariable(
            label='Is Valid'
            description='True when at least one selected name resolved to an Account ID.'
        )
        public Boolean isValid;

        @InvocableVariable(
            label='Message'
            description='Human-readable summary of the resolution outcome.'
        )
        public String message;
    }
}
