@IsTest
private class KhataReportEmailTest {
    @IsTest static void checksTime() {
        Datetime target = Datetime.newInstanceGmt(2026, 12, 16, 19, 30, 0);
        System.assert(KhataReportEmail.isDeliveryHour(target));
        System.assert(!KhataReportEmail.isDeliveryHour(target.addHours(-1)));
        System.assert(!KhataReportEmail.isDeliveryHour(target.addHours(1)));
    }

    @IsTest static void emailsWorkbook() {
        User staff = new User(Alias='kmtest', Email='kmtest@example.com',
            Username='kmtest.' + System.now().getTime() + '@example.com',
            LastName='MailTest', TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_US',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US',
            ProfileId=[SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1].Id);
        insert staff;
        System.runAs(staff) {
            Boolean denied = false;
            try { KhataController.sendReportNow(); }
            catch (AuraHandledException ex) { denied = true; }
            System.assert(denied);
        }
        insert new PermissionSetAssignment(AssigneeId=staff.Id,
            PermissionSetId=[SELECT Id FROM PermissionSet WHERE Name='Village_Shop_Khata_Staff'].Id);
        System.runAs(staff) {
            Contact c = new Contact(LastName='A & B', Khata_Customer__c=true);
            insert c;
            insert new Khata_Entry__c(Borrower__c=c.Id, Entry_Type__c='Credit Sale',
                Amount__c=125, Transaction_Date__c=Date.today(), Description__c='Test');
            Blob book = KhataReportEmail.workbook(KhataController.getCustomerReport(), 'Test');
            Compression.ZipReader reader = new Compression.ZipReader(book);
            String sheet = reader.extract(reader.getEntriesMap().get('xl/worksheets/sheet2.xml')).toString();
            System.assert(sheet.contains('A &amp; B'));
            System.assert(sheet.contains('125.00'));
            System.assert(sheet.contains('Credit Sale'));
            for (Compression.ZipEntry part : reader.getEntries()) {
                Dom.Document doc = new Dom.Document();
                doc.load(reader.extract(part).toString());
            }
            Test.startTest();
            System.assert(KhataController.sendReportNow() > 0);
            System.assertEquals(1, Limits.getEmailInvocations());
            Test.stopTest();
        }
    }
}
