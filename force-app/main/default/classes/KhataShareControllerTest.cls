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
        Id first = KhataController.createEntry(c.Id,'Credit Sale',250,Date.today(),Date.today(),'Wine','',null,null,null);
        Test.setCreatedDate(first, DateTime.now().addMinutes(-5));
        KhataShareController preview = new KhataShareController();
        System.assertEquals('shop@upi',preview.upi);
        System.assertNotEquals(null, preview.getReportJson());
        System.assert(preview.draft.contains('Sample') && preview.draft.contains('250.00'));
        Id second = KhataController.createEntry(c.Id,'Credit Sale',75,Date.today(),Date.today(),'Wine','',null,null,null);
        Test.setCreatedDate(second, DateTime.now().addMinutes(-2));
        params.put('lang','te');
        String te = new KhataShareController().draft;
        System.assert(te.contains('మునుపటి బాకీ: ₹250.00'));
        System.assert(te.contains('తాజా క్రెడిట్') && te.contains('₹325.00'));
        KhataController.createEntry(c.Id,'Payment',25,Date.today(),null,'','',null,null,null);
        String receipt = new KhataShareController().draft;
        System.assert(receipt.contains('మీ చెల్లింపు అందింది'));
        System.assert(receipt.contains('మునుపటి బాకీ: ₹325.00'));
        System.assert(receipt.contains('ఇంకా చెల్లించవలసిన బాకీ: ₹300.00'));
        System.assert(!receipt.contains('తాజా క్రెడిట్'));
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
