@IsTest
private class KhataReportEmailTest {
    @IsTest static void checksTime() {
        Datetime target = Datetime.newInstanceGmt(2026, 12, 16, 19, 30, 0);
        System.assertEquals(Date.newInstance(2026,12,16), KhataReportEmail.businessDate(target,true));
        System.assertEquals(Date.newInstance(2026,12,17), KhataReportEmail.businessDate(target,false));
        System.assert(KhataReportEmail.isDeliveryHour(target));
        System.assert(!KhataReportEmail.isDeliveryHour(target.addHours(-1)));
        System.assert(!KhataReportEmail.isDeliveryHour(target.addHours(1)));
    }

    @IsTest static void scheduledSubmission() {
        Id userId = UserInfo.getUserId();
        Id permissionId = [SELECT Id FROM PermissionSet WHERE Name='Village_Shop_Khata_Staff'].Id;
        if ([SELECT count() FROM PermissionSetAssignment WHERE AssigneeId=:userId AND PermissionSetId=:permissionId] == 0) {
            insert new PermissionSetAssignment(AssigneeId=userId, PermissionSetId=permissionId);
        }
        Datetime target = Datetime.newInstanceGmt(2026, 12, 18, 19, 30, 10);
        Test.startTest();
        System.assertEquals(null, KhataReportEmail.queueIfDue(target.addHours(1)));
        Id jobId = KhataReportEmail.queueIfDue(target);
        System.assertEquals(1, Limits.getQueueableJobs());
        Test.stopTest();
        System.assertEquals('Completed', [SELECT Status FROM AsyncApexJob WHERE Id=:jobId].Status);
    }

    @IsTest static void closingBalancesAndAgeing() {
        Date today = Date.valueOf(System.now().format('yyyy-MM-dd','Asia/Kolkata'));
        Date day = today.addDays(-1);
        Contact c = new Contact(LastName='Daily Summary',Khata_Customer__c=true);
        insert c;
        Test.setCreatedDate(c.Id, System.now().addDays(-45));
        insert new Khata_Entry__c(Borrower__c=c.Id,Entry_Type__c='Credit Sale',Amount__c=500,
            Transaction_Date__c=day.addDays(-40),Due_Date__c=day.addDays(-31));
        insert new Khata_Entry__c(Borrower__c=c.Id,Entry_Type__c='Payment',Amount__c=100,Transaction_Date__c=day);
        insert new Khata_Entry__c(Borrower__c=c.Id,Entry_Type__c='Credit Sale',Amount__c=50,Transaction_Date__c=today);
        String result = new KhataReportEmail.DailySummary(day,System.now(),true).plain;
        System.assert(result.contains('Previous outstanding: ₹500.00'));
        System.assert(result.contains('Closing outstanding: ₹400.00'));
        System.assert(result.contains('Over 30 days: ₹400.00'));
        System.assert(result.contains('Credit sales: ₹0.00'));
        System.assert(result.contains('Collections: ₹100.00'));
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
            KhataReportEmail.DailySummary summary = new KhataReportEmail.DailySummary(Date.today(), System.now(), false);
            System.assert(summary.html.contains('A &amp; B'));
            System.assert(summary.plain.contains('Credit sales: ₹125.00'));
            System.assert(summary.plain.contains('Current outstanding: ₹125.00'));
            System.assert(summary.plain.contains('₹125.00 / ₹0.00'));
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
