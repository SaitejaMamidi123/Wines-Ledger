@IsTest
private class KhataMaintenanceTest {
    @TestSetup static void setupAccess() {
        Id permission = [SELECT Id FROM PermissionSet WHERE Name='Village_Shop_Khata_Staff'].Id;
        Id current = UserInfo.getUserId();
        if ([SELECT count() FROM PermissionSetAssignment WHERE AssigneeId=:current AND PermissionSetId=:permission] == 0)
            insert new PermissionSetAssignment(AssigneeId=current, PermissionSetId=permission);
        User viewer = new User(Alias='viewtest', LastName='Viewer', Email='test@example.com',
            Username='viewer.'+System.now().getTime()+'@example.com', ProfileId=[SELECT Id FROM Profile WHERE Name='Standard Platform User' LIMIT 1].Id,
            TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_US', LanguageLocaleKey='en_US', EmailEncodingKey='UTF-8');
        insert viewer;
        insert new PermissionSetAssignment(AssigneeId=viewer.Id, PermissionSetId=permission);
    }

    private static Id post(Id customer, String kind, Integer amount, Integer days) {
        Khata_Entry__c entry = new Khata_Entry__c(Borrower__c=customer, Entry_Type__c=kind,
            Amount__c=amount, Transaction_Date__c=Date.today().addDays(days));
        insert entry;
        return entry.Id;
    }

    @IsTest static void onlySettledPrefix() {
        Contact c = new Contact(LastName='Settlement',Khata_Customer__c=true);
        insert c;
        Id sale=post(c.Id,'Credit Sale',100,-4);
        Id part=post(c.Id,'Payment',30,-3);
        Id paid=post(c.Id,'Payment',70,-2);
        Id newer=post(c.Id,'Credit Sale',45,-1);
        List<Id> prefix=new List<Id>{sale,part,paid};
        for (Id invalid : new List<Id>{sale,part,newer}) {
            try {
                KhataMaintenance.deleteSettled(c.Id,invalid,prefix,45);
                System.assert(false);
            } catch (AuraHandledException expected) {}
        }
        try {
            KhataMaintenance.deleteSettled(c.Id,paid,new List<Id>{paid},45);
            System.assert(false);
        } catch (AuraHandledException expected) {}
        try {
            KhataMaintenance.deleteSettled(c.Id,paid,prefix,46);
            System.assert(false);
        } catch (AuraHandledException expected) {}
        System.assertEquals(3,KhataMaintenance.deleteSettled(c.Id,paid,prefix,45));
        List<Khata_Entry__c> remaining=KhataController.getLedger(c.Id);
        System.assertEquals(1,remaining.size());
        System.assertEquals(newer,remaining[0].Id);
        System.assertEquals(45,remaining[0].Amount__c);
    }

    @IsTest static void staffCanOnlyClearSettledHistory() {
        User staff = [SELECT Id FROM User WHERE Alias='viewtest' LIMIT 1];
        Contact customer = new Contact(LastName='Staff settlement',Khata_Customer__c=true);
        insert customer;
        Id credit = post(customer.Id,'Credit Sale',100,-4);
        Id partial = post(customer.Id,'Payment',30,-3);
        Id settlement = post(customer.Id,'Payment',70,-2);
        Id newer = post(customer.Id,'Credit Sale',80,-1);
        System.runAs(staff) {
            System.assert(!Khata_Entry__c.SObjectType.getDescribe().isDeletable());
            System.assert(KhataMaintenance.mayDeleteEntries());
            try {
                KhataMaintenance.deleteSettled(customer.Id,partial,new List<Id>{credit,partial},80);
                System.assert(false,'Partial payment must not allow cleanup');
            } catch (AuraHandledException expected) {}
            System.assertEquals(3,KhataMaintenance.deleteSettled(customer.Id,settlement,
                new List<Id>{credit,partial,settlement},80));
            System.assertEquals(newer,KhataController.getLedger(customer.Id)[0].Id);
            System.assert(!Khata_Entry__c.SObjectType.getDescribe().isDeletable());
        }
    }

    @IsTest static void nonStaffCannotClear() {
        User staff = [SELECT Id FROM User WHERE Alias='viewtest' LIMIT 1];
        delete [SELECT Id FROM PermissionSetAssignment WHERE AssigneeId=:staff.Id
                AND PermissionSet.Name='Village_Shop_Khata_Staff'];
        System.runAs(staff) {
            try {
                KhataMaintenance.mayDeleteEntries();
                System.assert(false,'Non-staff must be blocked');
            } catch (AuraHandledException expected) {}
        }
    }

    @IsTest static void retainedLinkBlocksDeletion() {
        Contact c = new Contact(LastName='Linked',Khata_Customer__c=true);
        insert c;
        Id sale=post(c.Id,'Credit Sale',100,-4);
        Id paid=post(c.Id,'Payment',100,-3);
        post(c.Id,'Credit Sale',40,-2);
        Id later=post(c.Id,'Payment',10,-1);
        update new Khata_Entry__c(Id=later,Applied_To_Entry__c=sale);
        try {
            KhataMaintenance.deleteSettled(c.Id,paid,new List<Id>{sale,paid},30);
            System.assert(false);
        } catch (AuraHandledException expected) {}
        System.assertEquals(4,KhataController.getLedger(c.Id).size());
    }

    @IsTest static void filesAndTiming() {
        Datetime noon=Datetime.newInstanceGMT(2026,12,18,6,30,0);
        System.assert(KhataMaintenance.isNoon(noon));
        System.assert(!KhataMaintenance.isNoon(noon.addHours(1)));
        System.assert(!KhataMaintenance.isNoon(noon.addHours(-1)));
        Id doc=KhataMaintenance.save(noon,true);
        System.assertEquals(doc,KhataMaintenance.save(noon,true));
        Id manual=KhataMaintenance.saveNow();
        System.assertNotEquals(doc,manual);
        System.assertEquals(2,KhataMaintenance.savedReports().size());
        User viewer=[SELECT Id FROM User WHERE Alias='viewtest' LIMIT 1];
        System.assertEquals(1,[SELECT count() FROM ContentDocumentLink WHERE ContentDocumentId=:doc AND LinkedEntityId=:viewer.Id]);
        System.runAs(viewer) {
            try {
                KhataMaintenance.deleteReport(doc);
                System.assert(false);
            } catch (AuraHandledException expected) {}
        }
        KhataMaintenance.deleteReport(doc);
        System.assertEquals(1,KhataMaintenance.savedReports().size());
    }
}
