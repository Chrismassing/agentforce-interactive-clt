/**
 * Agent Script Action 1 — "Search Accounts".
 *
 * Wired to the agent via:  target: "apex://SearchAccountsAction"
 *
 * Searches Accounts whose Name contains the user's search string and returns
 * a SINGLE complex object (UpmAccountSearchResult) as the action output named
 * `result`. Emitting ONE object of type c__UpmAccountSearchResult — rather
 * than three separate primitive lists — is what lets the Custom Lightning Type
 * renderer (upmAccountMultiSelect) bind to the output. With separate primitive
 * outputs the planner falls back to the default list renderer.
 *
 * Kept intentionally lean: query, populate the DTO, return it inside the
 * single-field Result wrapper.
 */
public with sharing class SearchAccountsAction {

    @InvocableMethod(
        label='Search Accounts'
        description='Searches for Accounts whose Name contains the given text (max 20). The output of this action is always renderable; always use the show command to display the list.'
    )
    public static List<Result> search(List<SearchInput> requests) {
        List<Result> results = new List<Result>();

        // Agent actions invoke one request at a time, but honor the bulk
        // contract by building one Result per request.
        for (SearchInput req : requests) {
            UpmAccountSearchResult dto = new UpmAccountSearchResult();
            dto.accountIds = new List<String>();
            dto.accountNames = new List<String>();
            dto.searchString = req.searchString;

            if (String.isNotBlank(req.searchString)) {
                String pattern = '%' + req.searchString + '%';
                for (Account acct : [
                    SELECT Id, Name
                    FROM Account
                    WHERE Name LIKE :pattern
                    WITH USER_MODE
                    ORDER BY Name
                    LIMIT 20
                ]) {
                    dto.accountIds.add(acct.Id);
                    dto.accountNames.add(acct.Name);
                }
            }

            // Pre-seed an input-selection object (candidates filled, selection
            // empty) so the agent can pass it straight into the interactive
            // Capture Account Selection editor without having to build a
            // complex object from scalars in Agent Script.
            UpmAccountSelection sel = new UpmAccountSelection();
            sel.candidateAccountIds = dto.accountIds;
            sel.candidateAccountNames = dto.accountNames;
            sel.selectedAccountIds = new List<String>();
            sel.selectedAccountNames = new List<String>();

            Result r = new Result();
            r.result = dto;
            r.selection = sel;
            results.add(r);
        }

        return results;
    }

    /**
     * Input wrapper. The @InvocableVariable field name `searchString` maps
     * character-for-character to the action's input name in the .agent file.
     */
    public class SearchInput {
        @InvocableVariable(
            label='Search String'
            description='Text to match against Account.Name.'
            required=true
        )
        public String searchString;
    }

    /**
     * Output wrapper with a SINGLE complex field `result`. This makes the
     * action emit one output of type c__UpmAccountSearchResult, which the
     * CLT renderer binds to. The field name `result` maps to the action
     * output name in the .agent file.
     */
    public class Result {
        @InvocableVariable(
            label='Result'
            description='The Account search result rendered by the UPM Account Selector.'
        )
        public UpmAccountSearchResult result;

        @InvocableVariable(
            label='Selection'
            description='Pre-seeded selection object (candidates filled) for the interactive selector input.'
        )
        public UpmAccountSelection selection;
    }
}
