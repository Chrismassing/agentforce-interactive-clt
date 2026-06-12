/**
 * Unit tests for CaptureAccountSelectionAction (interactive input capture).
 *
 * The self-contained editor returns the user's final picks (selectedAccountIds
 * + parallel selectedAccountNames); the action passes them through.
 */
@IsTest
private class CaptureAccountSelectionActionTest {

    private static UpmAccountSelection buildSelection(
        List<String> pickedIds, List<String> pickedNames) {
        UpmAccountSelection sel = new UpmAccountSelection();
        sel.selectedAccountIds = pickedIds;
        sel.selectedAccountNames = pickedNames;
        return sel;
    }

    @IsTest
    static void capturesSelection() {
        UpmAccountSelection sel = buildSelection(
            new List<String>{ '001000000000001AAA', '001000000000003AAA' },
            new List<String>{ 'Acme Corporation', 'Acme Software' });

        CaptureAccountSelectionAction.CaptureInput in1 = new CaptureAccountSelectionAction.CaptureInput();
        in1.selection = sel;

        Test.startTest();
        List<CaptureAccountSelectionAction.Result> results =
            CaptureAccountSelectionAction.capture(
                new List<CaptureAccountSelectionAction.CaptureInput>{ in1 });
        Test.stopTest();

        CaptureAccountSelectionAction.Result r = results[0];
        System.assertEquals(true, r.isValid, 'A non-empty selection should be valid.');
        System.assertEquals(2, r.selectedAccountIds.size(), 'Two IDs passed through.');
        System.assertEquals('001000000000001AAA', r.selectedAccountIds[0]);
        System.assertEquals('001000000000003AAA', r.selectedAccountIds[1]);
        System.assertEquals(2, r.selectedAccountNames.size(), 'Two names passed through.');
        System.assertEquals('Acme Corporation', r.selectedAccountNames[0]);
        System.assertEquals('Acme Software', r.selectedAccountNames[1]);
    }

    @IsTest
    static void emptySelectionIsInvalid() {
        UpmAccountSelection sel = buildSelection(new List<String>(), new List<String>());

        CaptureAccountSelectionAction.CaptureInput in1 = new CaptureAccountSelectionAction.CaptureInput();
        in1.selection = sel;

        List<CaptureAccountSelectionAction.Result> results =
            CaptureAccountSelectionAction.capture(
                new List<CaptureAccountSelectionAction.CaptureInput>{ in1 });

        System.assertEquals(false, results[0].isValid, 'Empty selection is invalid.');
        System.assertEquals(0, results[0].selectedAccountIds.size());
    }

    @IsTest
    static void nullSelectionIsHandled() {
        CaptureAccountSelectionAction.CaptureInput in1 = new CaptureAccountSelectionAction.CaptureInput();
        // selection left null

        List<CaptureAccountSelectionAction.Result> results =
            CaptureAccountSelectionAction.capture(
                new List<CaptureAccountSelectionAction.CaptureInput>{ in1 });

        System.assertEquals(false, results[0].isValid, 'Null selection resolves to invalid.');
        System.assertEquals(0, results[0].selectedAccountIds.size());
    }
}
