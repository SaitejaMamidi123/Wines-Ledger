public without sharing class KhataDueAmountService {
    public static void recalculate(Set<Id> contactIds) {
        if (contactIds == null || contactIds.isEmpty()) {
            return;
        }

        Map<Id, Decimal> dueByContact = new Map<Id, Decimal>();
        for (AggregateResult result : [
            SELECT Borrower__c borrowerId, SUM(Amount__c) totalAmount
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds
                AND Entry_Type__c IN ('Credit Sale', 'Opening Balance')
            GROUP BY Borrower__c
        ]) {
            addAmount(
                dueByContact,
                (Id) result.get('borrowerId'),
                (Decimal) result.get('totalAmount'),
                1
            );
        }
        for (AggregateResult result : [
            SELECT Borrower__c borrowerId, SUM(Amount__c) totalAmount
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds AND Entry_Type__c = 'Payment'
            GROUP BY Borrower__c
        ]) {
            addAmount(
                dueByContact,
                (Id) result.get('borrowerId'),
                (Decimal) result.get('totalAmount'),
                -1
            );
        }
        for (AggregateResult result : [
            SELECT Borrower__c borrowerId, Adjustment_Direction__c direction,
                SUM(Amount__c) totalAmount
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds AND Entry_Type__c = 'Adjustment'
            GROUP BY Borrower__c, Adjustment_Direction__c
        ]) {
            Decimal direction =
                (String) result.get('direction') == 'Decrease' ? -1 : 1;
            addAmount(
                dueByContact,
                (Id) result.get('borrowerId'),
                (Decimal) result.get('totalAmount'),
                direction
            );
        }

        List<Contact> contactsToUpdate = new List<Contact>();
        for (Contact contact : [
            SELECT Id, Due_Amount__c
            FROM Contact
            WHERE Id IN :contactIds
        ]) {
            Decimal dueAmount = dueByContact.get(contact.Id);
            if (dueAmount == null || dueAmount < 0) {
                dueAmount = 0;
            }
            if (contact.Due_Amount__c != dueAmount) {
                contact.Due_Amount__c = dueAmount;
                contactsToUpdate.add(contact);
            }
        }
        if (!contactsToUpdate.isEmpty()) {
            Database.update(contactsToUpdate, AccessLevel.SYSTEM_MODE);
        }
    }

    private static void addAmount(
        Map<Id, Decimal> dueByContact,
        Id contactId,
        Decimal amount,
        Decimal multiplier
    ) {
        Decimal currentAmount = dueByContact.get(contactId);
        dueByContact.put(
            contactId,
            (currentAmount == null ? 0 : currentAmount) + amount * multiplier
        );
    }
}
