/**
 * Unit tests for the UPM Account Selector invocable actions:
 *   - SearchAccountsAction
 *   - ConfirmAccountSelectionAction
 *   - ProcessSelectedAccountsAction
 * and the UpmAccountSearchResult DTO.
 */
@IsTest
private class UpmAccountActionsTest {

    @TestSetup
    static void setup() {
        insert new List<Account>{
            new Account(Name = 'Acme Corporation'),
            new Account(Name = 'Acme Holdings'),
            new Account(Name = 'Globex')
        };
    }

    @IsTest
    static void searchReturnsMatchingAccounts() {
        SearchAccountsAction.SearchInput in1 = new SearchAccountsAction.SearchInput();
        in1.searchString = 'Acme';

        Test.startTest();
        List<SearchAccountsAction.Result> results =
            SearchAccountsAction.search(new List<SearchAccountsAction.SearchInput>{ in1 });
        Test.stopTest();

        System.assertEquals(1, results.size(), 'One Result per request expected.');
        UpmAccountSearchResult dto = results[0].result;
        System.assertEquals('Acme', dto.searchString, 'Search string should be echoed back.');
        System.assertEquals(2, dto.accountIds.size(), 'Two Acme accounts should match.');
        System.assertEquals(dto.accountIds.size(), dto.accountNames.size(),
            'IDs and names lists must stay parallel.');
        for (String name : dto.accountNames) {
            System.assert(name.startsWith('Acme'), 'Only Acme accounts should match: ' + name);
        }
    }

    @IsTest
    static void searchWithBlankStringReturnsEmpty() {
        SearchAccountsAction.SearchInput in1 = new SearchAccountsAction.SearchInput();
        in1.searchString = '';

        List<SearchAccountsAction.Result> results =
            SearchAccountsAction.search(new List<SearchAccountsAction.SearchInput>{ in1 });

        System.assertEquals(1, results.size());
        System.assertEquals(0, results[0].result.accountIds.size(),
            'Blank search should match nothing.');
    }

    @IsTest
    static void confirmResolvesSelectedNamesToIds() {
        List<Account> accts = [SELECT Id, Name FROM Account WHERE Name LIKE 'Acme%' ORDER BY Name];

        ConfirmAccountSelectionAction.ConfirmInput in1 =
            new ConfirmAccountSelectionAction.ConfirmInput();
        in1.candidateAccountIds = new List<String>{ accts[0].Id, accts[1].Id };
        in1.candidateAccountNames = new List<String>{ accts[0].Name, accts[1].Name };
        // Selected with different casing/whitespace to prove normalization.
        in1.selectedAccountNames = new List<String>{ '  ' + accts[1].Name.toUpperCase() + ' ' };

        Test.startTest();
        List<ConfirmAccountSelectionAction.Result> results =
            ConfirmAccountSelectionAction.confirm(
                new List<ConfirmAccountSelectionAction.ConfirmInput>{ in1 });
        Test.stopTest();

        ConfirmAccountSelectionAction.Result r = results[0];
        System.assertEquals(true, r.isValid, 'A matching name should be valid.');
        System.assertEquals(1, r.selectedAccountIds.size(), 'One ID should resolve.');
        System.assertEquals(accts[1].Id, r.selectedAccountIds[0],
            'Resolved ID should match the selected name regardless of case/whitespace.');
        // Echo-back: the resolved name should be the CANONICAL search-result name,
        // not the user's uppercased/padded input, and parallel to the IDs.
        System.assertEquals(1, r.selectedAccountNames.size(), 'One name should resolve.');
        System.assertEquals(accts[1].Name, r.selectedAccountNames[0],
            'Resolved name should be the canonical account name for echo-back.');
    }

    @IsTest
    static void confirmWithNoMatchIsInvalid() {
        ConfirmAccountSelectionAction.ConfirmInput in1 =
            new ConfirmAccountSelectionAction.ConfirmInput();
        in1.candidateAccountIds = new List<String>{ '001000000000001AAA' };
        in1.candidateAccountNames = new List<String>{ 'Acme Corporation' };
        in1.selectedAccountNames = new List<String>{ 'Nonexistent Co' };

        List<ConfirmAccountSelectionAction.Result> results =
            ConfirmAccountSelectionAction.confirm(
                new List<ConfirmAccountSelectionAction.ConfirmInput>{ in1 });

        System.assertEquals(false, results[0].isValid,
            'A non-matching name should be invalid.');
        System.assertEquals(0, results[0].selectedAccountIds.size());
    }

    @IsTest
    static void confirmHandlesNullInputs() {
        ConfirmAccountSelectionAction.ConfirmInput in1 =
            new ConfirmAccountSelectionAction.ConfirmInput();
        // All fields left null.

        List<ConfirmAccountSelectionAction.Result> results =
            ConfirmAccountSelectionAction.confirm(
                new List<ConfirmAccountSelectionAction.ConfirmInput>{ in1 });

        System.assertEquals(false, results[0].isValid, 'Null inputs resolve to invalid.');
        System.assertEquals(0, results[0].selectedAccountIds.size());
    }

    @IsTest
    static void processReturnsConfirmationMessage() {
        ProcessSelectedAccountsAction.ProcessInput in1 =
            new ProcessSelectedAccountsAction.ProcessInput();
        in1.selectedAccountIds = new List<String>{ '001000000000001AAA', '001000000000002AAA' };

        Test.startTest();
        List<ProcessSelectedAccountsAction.Result> results =
            ProcessSelectedAccountsAction.process(
                new List<ProcessSelectedAccountsAction.ProcessInput>{ in1 });
        Test.stopTest();

        String msg = results[0].confirmationMessage;
        System.assert(msg.contains('Processing 2 account(s)'),
            'Message should report the count: ' + msg);
        System.assert(msg.contains('001000000000001AAA'),
            'Message should list the IDs: ' + msg);
    }

    @IsTest
    static void processHandlesNullList() {
        ProcessSelectedAccountsAction.ProcessInput in1 =
            new ProcessSelectedAccountsAction.ProcessInput();

        List<ProcessSelectedAccountsAction.Result> results =
            ProcessSelectedAccountsAction.process(
                new List<ProcessSelectedAccountsAction.ProcessInput>{ in1 });

        System.assert(results[0].confirmationMessage.contains('Processing 0 account(s)'),
            'Null list should be treated as zero accounts.');
    }
}
