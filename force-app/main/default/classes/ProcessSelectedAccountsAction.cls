/**
 * Agent Script Action 2 — "Process Selected Accounts".
 *
 * Wired to the agent via:  target: "apex://ProcessSelectedAccountsAction"
 *
 * Downstream action: receives the Account IDs the user selected and runs
 * business logic against them. This is a STUB for the MVP — it logs and
 * returns a confirmation message. UPM replaces the body in execute() with
 * real logic; the input contract (selectedAccountIds) stays fixed.
 *
 * NOTE: the @InvocableMethod returns List<Result> (a wrapper), NOT a bare
 * List<String>. A bare primitive-list return triggers an "Internal Error"
 * at agent publish time (Agent Script known issue: actions need an output
 * type contract). The single output field is `confirmationMessage`.
 */
public with sharing class ProcessSelectedAccountsAction {

    @InvocableMethod(
        label='Process Selected Accounts'
        description='Processes the Accounts the user selected and returns a confirmation message.'
    )
    public static List<Result> process(List<ProcessInput> requests) {
        List<Result> results = new List<Result>();

        for (ProcessInput req : requests) {
            List<String> ids = req.selectedAccountIds == null
                ? new List<String>() : req.selectedAccountIds;

            // --- STUB: replace with real downstream business logic. ---
            String message = 'Processing ' + ids.size() + ' account(s): '
                + String.join(ids, ', ');
            System.debug(LoggingLevel.INFO, message);

            Result r = new Result();
            r.confirmationMessage = message;
            results.add(r);
        }

        return results;
    }

    public class ProcessInput {
        @InvocableVariable(
            label='Selected Account IDs'
            description='Account IDs to process.'
            required=true
        )
        public List<String> selectedAccountIds;
    }

    public class Result {
        @InvocableVariable(
            label='Confirmation Message'
            description='Human-readable confirmation of what was processed.'
        )
        public String confirmationMessage;
    }
}
