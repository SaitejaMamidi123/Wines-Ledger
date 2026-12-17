@IsTest
private class KhataShareControllerTest {
    @IsTest static void verifyPreview() {
        Contact c = new Contact(LastName='Sample', Khata_Customer__c=true);
        insert c;
        KhataController.saveUpiId('shop@upi');
        Test.setCurrentPage(Page.KhataShare);
        Map<String,String> params = ApexPages.currentPage().getParameters();
        params.put('mode','balance');
        params.put('cid',c.Id);
        params.put('ts',String.valueOf(DateTime.now().getTime()));
        System.assertEquals(null,new KhataShareController().upi);
        KhataController.createEntry(c.Id,'Credit Sale',250,Date.today(),Date.today(),'Wine','',null,null,null);
        KhataShareController preview = new KhataShareController();
        System.assertEquals('shop@upi',preview.upi);
        System.assert(preview.draft.contains('Sample') && preview.draft.contains('250.00'));
        params.put('mode','qr');
        System.assertEquals(null,new KhataShareController().draft);
        System.assertEquals('shop@upi',new KhataShareController().upi);
        params.put('ts','0');
        System.assertEquals(null,new KhataShareController().upi);
        params.put('cid','invalid');
        System.assertEquals(null,new KhataShareController().upi);
        params.put('mode','unknown');
        System.assertEquals(null,new KhataShareController().upi);
    }
}
