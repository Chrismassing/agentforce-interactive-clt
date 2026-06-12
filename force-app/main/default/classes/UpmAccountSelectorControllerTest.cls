@IsTest
private class UpmAccountSelectorControllerTest {

    @TestSetup
    static void setup() {
        insert new List<Account>{
            new Account(Name = 'Acme Corporation'),
            new Account(Name = 'Acme Holdings'),
            new Account(Name = 'Globex')
        };
    }

    @IsTest
    static void searchReturnsMatches() {
        Test.startTest();
        List<UpmAccountSelectorController.AccountOption> opts =
            UpmAccountSelectorController.searchAccounts('Acme');
        Test.stopTest();

        System.assertEquals(2, opts.size(), 'Two Acme accounts should match.');
        for (UpmAccountSelectorController.AccountOption o : opts) {
            System.assert(o.name.startsWith('Acme'), 'Only Acme matches: ' + o.name);
            System.assertNotEquals(null, o.id, 'Each option should carry an Id.');
        }
    }

    @IsTest
    static void blankSearchReturnsEmpty() {
        System.assertEquals(0, UpmAccountSelectorController.searchAccounts('').size(),
            'Blank search returns nothing.');
        System.assertEquals(0, UpmAccountSelectorController.searchAccounts(null).size(),
            'Null search returns nothing.');
    }

    @IsTest
    static void cacheThenFetchRoundTrip() {
        // No term cached yet -> empty.
        System.assertEquals('', UpmAccountSelectorController.getRecentSearchTerm(),
            'Initially nothing is cached.');

        // Cache a term via the action, then read it back via the controller.
        CacheSearchTermAction.CacheInput in1 = new CacheSearchTermAction.CacheInput();
        in1.searchString = 'Acme';

        Test.startTest();
        List<CacheSearchTermAction.Result> res =
            CacheSearchTermAction.cache(new List<CacheSearchTermAction.CacheInput>{ in1 });
        Test.stopTest();

        System.assertEquals(true, res[0].cached, 'Term should be cached.');
        System.assertEquals('Acme', UpmAccountSelectorController.getRecentSearchTerm(),
            'Cached term should be readable for the running user.');
    }
}
