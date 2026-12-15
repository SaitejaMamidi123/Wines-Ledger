@IsTest
private class KhataDueAmountServiceTest {
    private static Contact createCustomer(String name) {
        Contact customer = new Contact(LastName = name, Khata_Customer__c = true);
        insert customer;
        return customer;
    }

    private static Khata_Entry__c createEntry(
        Id contactId,
        String entryType,
        Decimal amount,
        String adjustmentDirection
    ) {
        return new Khata_Entry__c(
            Borrower__c = contactId,
            Entry_Type__c = entryType,
            Amount__c = amount,
            Transaction_Date__c = Date.today(),
            Adjustment_Direction__c = adjustmentDirection,
            Adjustment_Reason__c = entryType == 'Adjustment' ? 'Test adjustment' : null
        );
    }

    private static Decimal getDueAmount(Id contactId) {
        return [
            SELECT Due_Amount__c
            FROM Contact
            WHERE Id = :contactId
        ].Due_Amount__c;
    }

    @IsTest
    static void recalculatesEntriesAcrossLedgerChanges() {
        Contact firstCustomer = createCustomer('First customer');
        Contact secondCustomer = createCustomer('Second customer');
        Khata_Entry__c sale = createEntry(firstCustomer.Id, 'Credit Sale', 100, null);
        Khata_Entry__c payment = createEntry(firstCustomer.Id, 'Payment', 25, null);
        insert new List<Khata_Entry__c>{
            sale,
            payment,
            createEntry(firstCustomer.Id, 'Adjustment', 20, 'Decrease'),
            createEntry(firstCustomer.Id, 'Adjustment', 5, 'Increase')
        };
        System.assertEquals(60, getDueAmount(firstCustomer.Id));

        payment.Amount__c = 40;
        update payment;
        System.assertEquals(45, getDueAmount(firstCustomer.Id));

        payment.Borrower__c = secondCustomer.Id;
        update payment;
        System.assertEquals(85, getDueAmount(firstCustomer.Id));
        System.assertEquals(0, getDueAmount(secondCustomer.Id));

        delete sale;
        System.assertEquals(0, getDueAmount(firstCustomer.Id));
        undelete sale;
        System.assertEquals(85, getDueAmount(firstCustomer.Id));
    }

    @IsTest
    static void batchBackfillRecalculatesExistingCustomers() {
        Contact customer = createCustomer('Backfill customer');
        insert createEntry(customer.Id, 'Credit Sale', 90, null);
        customer.Due_Amount__c = 1;
        update customer;

        Test.startTest();
        Database.executeBatch(new KhataDueAmountBackfill(), 200);
        Test.stopTest();

        System.assertEquals(90, getDueAmount(customer.Id));
    }
}
