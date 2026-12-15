trigger KhataEntryDueAmount on Khata_Entry__c (
    after insert,
    after update,
    after delete,
    after undelete
) {
    Set<Id> contactIds = new Set<Id>();
    if (Trigger.isInsert || Trigger.isUpdate || Trigger.isUndelete) {
        for (Khata_Entry__c entry : Trigger.new) {
            if (entry.Borrower__c != null) {
                contactIds.add(entry.Borrower__c);
            }
        }
    }
    if (Trigger.isUpdate || Trigger.isDelete) {
        for (Khata_Entry__c entry : Trigger.old) {
            if (entry.Borrower__c != null) {
                contactIds.add(entry.Borrower__c);
            }
        }
    }
    KhataDueAmountService.recalculate(contactIds);
}
