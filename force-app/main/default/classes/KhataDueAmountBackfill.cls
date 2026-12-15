public without sharing class KhataDueAmountBackfill implements Database.Batchable<SObject> {
    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator(
            'SELECT Id FROM Contact WHERE Khata_Customer__c = true'
        );
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        Set<Id> contactIds = new Set<Id>();
        for (SObject contact : scope) {
            contactIds.add((Id) contact.get('Id'));
        }
        KhataDueAmountService.recalculate(contactIds);
    }

    public void finish(Database.BatchableContext context) {
    }
}
