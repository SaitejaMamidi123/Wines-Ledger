public with sharing class KhataMaintenance implements Schedulable {
    private static final String PREFIX = 'Nyavanandi-Wines-Ledger-';
    private static final String MARKER = 'Khata staff ledger snapshot v1';
    private static final String INDIA = 'Asia/Kolkata';

    private static Set<Id> staff() {
        Set<Id> users = new Set<Id>();
        for (PermissionSetAssignment a : [
            SELECT AssigneeId FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'Village_Shop_Khata_Staff'
            AND IsActive = true AND Assignee.IsActive = true
        ]) users.add(a.AssigneeId);
        if (!users.contains(UserInfo.getUserId())) throw new AuraHandledException('Staff access required.');
        return users;
    }

    @AuraEnabled
    public static Boolean mayDeleteEntries() {
        staff();
        return Khata_Entry__c.SObjectType.getDescribe().isAccessible();
    }

    @AuraEnabled
    public static Integer deleteSettled(Id customer, Id payment, List<Id> expectedIds, Decimal expectedBalance) {
        if (!mayDeleteEntries() || customer == null || payment == null || expectedIds == null)
            throw new AuraHandledException('Staff ledger access and a settlement are required.');
        List<Contact> locked = [SELECT Id FROM Contact WHERE Id = :customer AND Khata_Customer__c = true
                                WITH USER_MODE FOR UPDATE];
        if (locked.isEmpty()) throw new AuraHandledException('Customer not available.');
        List<Khata_Entry__c> lockedEntries = [SELECT Id FROM Khata_Entry__c WHERE Borrower__c = :customer
                                              WITH USER_MODE FOR UPDATE];
        List<Khata_Entry__c> entries = [
            SELECT Id, Entry_Type__c, Amount__c, Adjustment_Direction__c, Applied_To_Entry__c
            FROM Khata_Entry__c WHERE Borrower__c = :customer WITH USER_MODE
            ORDER BY Transaction_Date__c, CreatedDate, Id
        ];
        Decimal balance = 0;
        Boolean settled = false;
        List<Khata_Entry__c> removeRows = new List<Khata_Entry__c>();
        Set<Id> ids = new Set<Id>();
        for (Khata_Entry__c entry : entries) {
            balance += KhataController.signedAmount(entry);
            if (settled) continue;
            removeRows.add(entry);
            ids.add(entry.Id);
            if (entry.Id == payment) {
                if (entry.Entry_Type__c != 'Payment' || balance != 0)
                    throw new AuraHandledException('Only a payment that cleared the balance can close a period.');
                settled = true;
            }
        }
        if (!settled || balance != expectedBalance || lockedEntries.size() != entries.size() ||
            ids.size() != expectedIds.size() || !ids.equals(new Set<Id>(expectedIds)))
            throw new AuraHandledException('Ledger changed. Refresh and review before deleting.');
        new SettledCleanup().removeVerified(customer, entries.size(), ids, removeRows);
        return ids.size();
    }

    // Only the server-selected zero-balance prefix may bypass ordinary delete permissions.
    // Recheck scope without sharing so hidden rows cannot make a partial ledger look settled.
    private without sharing class SettledCleanup {
        public void removeVerified(Id customer, Integer visibleCount, Set<Id> ids, List<Khata_Entry__c> rows) {
            if ([SELECT count() FROM Khata_Entry__c WHERE Borrower__c = :customer WITH SYSTEM_MODE] != visibleCount)
                throw new AuraHandledException('The full ledger is required. Nothing was deleted.');
            if ([SELECT count() FROM Khata_Entry__c WHERE Applied_To_Entry__c IN :ids AND Id NOT IN :ids WITH SYSTEM_MODE] > 0)
                throw new AuraHandledException('A retained payment references an older purchase. Nothing was deleted.');
            delete as system rows;
        }
    }

    public void execute(SchedulableContext context) {
        Datetime stamp = System.now();
        if (isNoon(stamp)) save(stamp, true);
    }

    // 22:30 and 23:30 Pacific cover 06:30 UTC across US daylight saving changes.
    @TestVisible private static Boolean isNoon(Datetime stamp) {
        return stamp.format('HH', INDIA) == '12';
    }

    @AuraEnabled
    public static Id saveNow() {
        return save(System.now(), false);
    }

    @TestVisible private static Id save(Datetime stamp, Boolean daily) {
        Set<Id> recipients = staff();
        String title = PREFIX + stamp.format('yyyy-MM-dd', INDIA) +
            (daily ? '-Noon' : '-' + stamp.format('HH-mm-ss', INDIA) + '-IST');
        if (daily) {
            List<ContentVersion> existing = [SELECT ContentDocumentId FROM ContentVersion
                WHERE Title = :title AND IsLatest = true AND CreatedById = :UserInfo.getUserId() LIMIT 1];
            if (!existing.isEmpty()) return existing[0].ContentDocumentId;
        }
        Blob book = KhataReportEmail.workbook(KhataController.getCustomerReport(),
            stamp.format('yyyy-MM-dd HH:mm', INDIA) + ' IST');
        ContentVersion version = new ContentVersion(Title=title, PathOnClient=title+'.xlsx',
            Description=MARKER, VersionData=book);
        insert as user version;
        Id document = [SELECT ContentDocumentId FROM ContentVersion WHERE Id=:version.Id].ContentDocumentId;
        recipients.remove(UserInfo.getUserId());
        List<ContentDocumentLink> viewers = new List<ContentDocumentLink>();
        for (Id recipient : recipients) viewers.add(new ContentDocumentLink(
            ContentDocumentId=document, LinkedEntityId=recipient, ShareType='V'));
        if (!viewers.isEmpty()) insert viewers;
        return document;
    }

    public class Snapshot {
        @AuraEnabled public Id documentId;
        @AuraEnabled public String title;
        @AuraEnabled public Boolean canDelete;
    }

    @AuraEnabled
    public static List<Snapshot> savedReports() {
        staff();
        String pattern = PREFIX + '%';
        List<Snapshot> reports = new List<Snapshot>();
        for (ContentVersion v : [SELECT ContentDocumentId, Title, Description, ContentDocument.OwnerId
            FROM ContentVersion WHERE IsLatest=true AND Title LIKE :pattern AND FileExtension='xlsx'
            WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 100]) {
            if (v.Description != MARKER) continue;
            Snapshot row = new Snapshot();
            row.documentId = v.ContentDocumentId;
            row.title = v.Title;
            row.canDelete = v.ContentDocument.OwnerId == UserInfo.getUserId();
            reports.add(row);
        }
        return reports;
    }

    @AuraEnabled
    public static void deleteReport(Id documentId) {
        staff();
        List<ContentDocument> docs = [SELECT Id, Title, LatestPublishedVersion.Description, FileExtension
            FROM ContentDocument WHERE Id=:documentId AND OwnerId=:UserInfo.getUserId() WITH USER_MODE];
        if (docs.isEmpty() || !docs[0].Title.startsWith(PREFIX) || docs[0].FileExtension != 'xlsx' ||
            docs[0].LatestPublishedVersion.Description != MARKER)
            throw new AuraHandledException('Only the owner can remove a saved report here.');
        delete as user docs;
    }
}
