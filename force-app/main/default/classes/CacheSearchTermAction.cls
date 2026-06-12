/**
 * Agent Script Action — "Cache Search Term" (side-channel for the selector).
 *
 * Wired to the agent via:  target: "apex://CacheSearchTermAction"
 *
 * Stores the Account search term the employee typed in chat into a per-user
 * hierarchy custom setting (UPM_Search_Context__c). The interactive selector
 * editor (upmAccountSelectInput) reads it back at mount to pre-fill its search
 * box — WITHOUT the term ever entering the editor's gated action input (which
 * would make the planner skip the user_input wait).
 *
 * Side-channel only: this action's output is a non-displayable ack and the
 * downstream Capture Account Selection action does NOT depend on it, so the
 * editor still renders and waits even if this is skipped.
 */
public with sharing class CacheSearchTermAction {

    @InvocableMethod(
        label='Cache Search Term'
        description='Stores the Account search term the employee provided so the interactive selector can pre-fill its search box.'
    )
    public static List<Result> cache(List<CacheInput> requests) {
        List<Result> results = new List<Result>();

        for (CacheInput req : requests) {
            Result r = new Result();
            r.cached = false;

            try {
                // Hierarchy custom setting: getInstance() resolves to the
                // running user's record (org default if none). Upsert the org-
                // identified instance so the editor's getInstance() reads it back.
                UPM_Search_Context__c ctx = UPM_Search_Context__c.getInstance(UserInfo.getUserId());
                if (ctx == null || ctx.Id == null) {
                    ctx = new UPM_Search_Context__c(SetupOwnerId = UserInfo.getUserId());
                }
                ctx.Search_Term__c = req.searchString;
                upsert ctx;
                r.cached = true;
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'CacheSearchTermAction failed: ' + e.getMessage());
            }

            results.add(r);
        }

        return results;
    }

    public class CacheInput {
        @InvocableVariable(
            label='Search String'
            description='The Account name the employee wants to search for.'
            required=true
        )
        public String searchString;
    }

    public class Result {
        @InvocableVariable(
            label='Cached'
            description='True if the search term was stored.'
        )
        public Boolean cached;
    }
}
