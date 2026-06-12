/**
 * Controller for the self-contained upmAccountSelectInput editor LWC.
 *
 * The editor calls searchAccounts() imperatively as the user types a search
 * term INSIDE the widget, so the editor needs no pre-seeded candidate data and
 * its action input can stay unbound (which is what makes the planner render the
 * editor and wait for the user's submit).
 */
public with sharing class UpmAccountSelectorController {

    @AuraEnabled(cacheable=true)
    public static List<AccountOption> searchAccounts(String searchString) {
        List<AccountOption> options = new List<AccountOption>();
        if (String.isBlank(searchString)) {
            return options;
        }
        String pattern = '%' + searchString + '%';
        for (Account acct : [
            SELECT Id, Name
            FROM Account
            WHERE Name LIKE :pattern
            WITH USER_MODE
            ORDER BY Name
            LIMIT 20
        ]) {
            AccountOption o = new AccountOption();
            o.id = acct.Id;
            o.name = acct.Name;
            options.add(o);
        }
        return options;
    }

    /**
     * Returns the running user's most recently cached search term (set by
     * CacheSearchTermAction), so the editor can pre-fill its search box at
     * mount. Returns '' when nothing is cached. Not cacheable — the value
     * changes per conversation turn.
     */
    @AuraEnabled(cacheable=false)
    public static String getRecentSearchTerm() {
        UPM_Search_Context__c ctx = UPM_Search_Context__c.getInstance(UserInfo.getUserId());
        return (ctx != null && ctx.Search_Term__c != null) ? ctx.Search_Term__c : '';
    }

    public class AccountOption {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
    }
}
