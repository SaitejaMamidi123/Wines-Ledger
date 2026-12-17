@IsTest
private class KhataControllerTest {
    @TestSetup
    static void createStaffUser() {
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        User staff = new User(
            Alias = 'khatatst',
            Email = 'khata.test@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Khata Test',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'khata.test.' + String.valueOf(DateTime.now().getTime()) + '@example.com'
        );
        insert staff;
        PermissionSet staffPermission = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Village_Shop_Khata_Staff'
            LIMIT 1
        ];
        insert new PermissionSetAssignment(
            AssigneeId = staff.Id,
            PermissionSetId = staffPermission.Id
        );
    }

    private static User getStaffUser() {
        return [
            SELECT Id
            FROM User
            WHERE Alias = 'khatatst' AND LastName = 'Khata Test'
            LIMIT 1
        ];
    }

    private static Contact createBorrower(String lastName, String mobile) {
        Contact contact = new Contact(
            LastName = lastName,
            MobilePhone = mobile,
            Normalized_Mobile__c = String.isBlank(mobile) ? null : mobile.replaceAll('[^0-9]', ''),
            Khata_Customer__c = true
        );
        insert contact;
        return contact;
    }

    @IsTest
    static void recordsLedgerAndCalculatesBalance() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Test Borrower', '98765 43210');
            Test.startTest();
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 6000, Date.today().addDays(-10), Date.today().addDays(-2),
                'Wine', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Payment', 1000, Date.today(), null, '', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Adjustment', 200, Date.today(), null, '', '', 'Decrease', 'Correction', null
            );
            KhataController.DashboardData data = KhataController.getDashboard(null, null, 'Test');
            Test.stopTest();

            System.assertEquals(4800, data.outstanding);
            System.assertEquals(4800, data.overdue);
            System.assertEquals(4800, data.age1To7);
            System.assertEquals(1000, data.collections);
            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(contact.Id, data.borrowers[0].contactId);
            System.assertEquals(3, data.borrowers[0].activityCount);
            System.assertEquals(3, KhataController.getLedger(contact.Id).size());
        }
    }

    @IsTest
    static void notifiesOtherStaffForNewCustomersAndEntries() {
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        User otherStaff = new User(
            Alias = 'khataoth',
            Email = 'khata.other@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Other Staff',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'khata.other.' + String.valueOf(DateTime.now().getTime()) + '@example.com'
        );
        insert otherStaff;
        PermissionSet staffPermission = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Village_Shop_Khata_Staff'
            LIMIT 1
        ];
        insert new PermissionSetAssignment(
            AssigneeId = otherStaff.Id,
            PermissionSetId = staffPermission.Id
        );

        System.runAs(getStaffUser()) {
            Set<String> recipientIds = KhataNotificationService.otherStaffRecipientIds();
            System.assert(recipientIds.contains(String.valueOf(otherStaff.Id)));
            System.assert(!recipientIds.contains(String.valueOf(getStaffUser().Id)));

            Test.startTest();
            KhataController.BorrowerResult result = KhataController.saveBorrower(
                null,
                null,
                'Notification Customer',
                '98765 43210',
                'Village',
                25,
                null,
                null,
                null,
                null,
                null
            );
            Id entryId = KhataController.createEntry(
                result.contactId,
                'Credit Sale',
                1250,
                Date.today(),
                Date.today().addDays(10),
                'Wine',
                null,
                null,
                null,
                null
            );
            Test.stopTest();

            System.assertNotEquals(null, result.contactId);
            Contact savedContact = [
                SELECT Name
                FROM Contact
                WHERE Id = :result.contactId
            ];
            System.assertEquals('Notification Customer', savedContact.Name);
            System.assertEquals(
                'New customer added: Notification Customer',
                KhataController.customerNotificationBody(savedContact.Name)
            );
            System.assertNotEquals(null, entryId);
            System.assertEquals(
                1,
                [SELECT COUNT() FROM Khata_Entry__c WHERE Id = :entryId AND Borrower__c = :result.contactId]
            );
        }
    }

    @IsTest
    static void staffCanEditKhataContactOwnedByAnotherStaffUser() {
        Profile standardProfile = [
            SELECT Id
            FROM Profile
            WHERE Name = 'Standard User'
            LIMIT 1
        ];
        User otherStaff = new User(
            Alias = 'khataedt',
            Email = 'khata.editor@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Khata Editor',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'khata.editor.' + String.valueOf(DateTime.now().getTime()) + '@example.com'
        );
        insert otherStaff;

        PermissionSet staffPermission = [
            SELECT Id
            FROM PermissionSet
            WHERE Name = 'Village_Shop_Khata_Staff'
            LIMIT 1
        ];
        insert new PermissionSetAssignment(
            AssigneeId = otherStaff.Id,
            PermissionSetId = staffPermission.Id
        );

        Contact contact;
        System.runAs(getStaffUser()) {
            contact = new Contact(LastName = 'Owned By Other Staff', Khata_Customer__c = true);
            insert contact;
        }

        System.runAs(otherStaff) {
            KhataController.ContactEditDetails details =
                KhataController.getContactDetails(contact.Id);
            System.assertEquals('Owned By Other Staff', details.lastName);
            KhataController.saveContactDetails(
                contact.Id,
                'Updated',
                'Edited By Staff',
                '98765 43210',
                'Updated Village',
                26,
                'English'
            );
        }

        Contact updatedContact = [
            SELECT FirstName, LastName, MobilePhone, Village_Area__c, Age__c,
                Preferred_Language__c
            FROM Contact
            WHERE Id = :contact.Id
        ];
        System.assertEquals('Updated', updatedContact.FirstName);
        System.assertEquals('Edited By Staff', updatedContact.LastName);
        System.assertEquals('98765 43210', updatedContact.MobilePhone);
        System.assertEquals('Updated Village', updatedContact.Village_Area__c);
        System.assertEquals(26, updatedContact.Age__c);
        System.assertEquals('English', updatedContact.Preferred_Language__c);
    }

    @IsTest
    static void notificationTextOnlyIncludesActionCustomerAndAmount() {
        System.assertEquals(
            'Credit taken by Customer Name: ₹1250.75',
            KhataController.entryNotificationBody('Customer Name', 'Credit Sale', 1250.75, null)
        );
        System.assertEquals(
            'Payment made by Customer Name: ₹500.25',
            KhataController.entryNotificationBody('Customer Name', 'Payment', 500.25, null)
        );
    }

    @IsTest
    static void customerReportIncludesPaidCustomersAndLedgerEntries() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Report Borrower', '98765 43210');
            KhataController.createEntry(
                contact.Id,
                'Credit Sale',
                750,
                Date.today(),
                Date.today().addDays(10),
                'Report purchase',
                null,
                null,
                null,
                null
            );
            KhataController.createEntry(
                contact.Id,
                'Payment',
                750,
                Date.today(),
                null,
                null,
                null,
                null,
                null,
                null
            );

            List<KhataController.ReportCustomer> report = KhataController.getCustomerReport();
            KhataController.ReportCustomer customer;
            for (KhataController.ReportCustomer row : report) {
                if (row.contactId == contact.Id) {
                    customer = row;
                    break;
                }
            }

            System.assertNotEquals(null, customer, 'Paid customers must still appear in the report.');
            System.assertEquals(0, customer.dueAmount);
            System.assertEquals(2, customer.entries.size());
            System.assertEquals('Credit Sale', customer.entries[0].entryType);
            System.assertEquals('Payment', customer.entries[1].entryType);
            System.assertEquals('98765 43210', customer.mobile);
        }
    }

    @IsTest
    static void paidPurchasesDisappearAndCannotBeAppliedAgain() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Payment Options Borrower', null);
            Id firstPurchase = KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today().addDays(-10), null,
                'First purchase', '', null, null, null
            );
            Id secondPurchase = KhataController.createEntry(
                contact.Id, 'Credit Sale', 500, Date.today().addDays(-5), null,
                'Second purchase', '', null, null, null
            );

            List<KhataController.PaymentPurchaseOption> options =
                KhataController.getOpenPurchases(contact.Id);
            System.assertEquals(2, options.size());

            KhataController.createEntry(
                contact.Id, 'Payment', 1000, Date.today(), null, '', '', null, null, firstPurchase
            );
            options = KhataController.getOpenPurchases(contact.Id);
            System.assertEquals(1, options.size());
            System.assertEquals(secondPurchase, options[0].entryId);
            System.assertEquals(500, options[0].remainingAmount);

            Boolean rejectedClosedPurchase = false;
            try {
                KhataController.createEntry(
                    contact.Id, 'Payment', 100, Date.today(), null, '', '', null, null, firstPurchase
                );
            } catch (AuraHandledException ex) {
                rejectedClosedPurchase = true;
            }
            System.assert(rejectedClosedPurchase, 'A closed purchase must not accept another applied payment.');

            KhataController.createEntry(
                contact.Id, 'Payment', 200, Date.today(), null, '', '', null, null, secondPurchase
            );
            options = KhataController.getOpenPurchases(contact.Id);
            System.assertEquals(300, options[0].remainingAmount);

            KhataController.createEntry(
                contact.Id, 'Payment', 300, Date.today(), null, '', '', null, null, secondPurchase
            );
            System.assertEquals(0, KhataController.getOpenPurchases(contact.Id).size());

            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Payment Options');
            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(null, data.borrowers[0].oldestCreditDate);
            System.assertEquals(0, data.borrowers[0].oldestCreditBalance);
        }
    }

    @IsTest
    static void rejectsPaymentsAboveTheCurrentBalance() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Overpayment Borrower', null);
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today(), null,
                'Purchase', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Payment', 400, Date.today(), null, '', '', null, null, null
            );

            Boolean rejectedOverpayment = false;
            try {
                KhataController.createEntry(
                    contact.Id, 'Payment', 600.01, Date.today(), null, '', '', null, null, null
                );
            } catch (AuraHandledException ex) {
                rejectedOverpayment = true;
            }
            System.assert(
                rejectedOverpayment,
                'A payment greater than the current balance must be rejected.'
            );
            System.assertEquals(
                2,
                [SELECT COUNT() FROM Khata_Entry__c WHERE Borrower__c = :contact.Id],
                'Rejected payments must not create ledger entries.'
            );

            KhataController.createEntry(
                contact.Id, 'Payment', 600, Date.today(), null, '', '', null, null, null
            );
            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Overpayment');
            System.assertEquals(0, data.borrowers[0].balance);
        }
    }

    @IsTest
    static void defaultsPaymentToOldestOpenCredit() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Oldest Payment Borrower', null);
            Id oldestPurchase = KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today().addDays(-10), null,
                'Oldest purchase', '', null, null, null
            );
            Id newerPurchase = KhataController.createEntry(
                contact.Id, 'Credit Sale', 500, Date.today().addDays(-5), null,
                'Newer purchase', '', null, null, null
            );

            Id paymentId = KhataController.createEntry(
                contact.Id, 'Payment', 200, Date.today(), null, '', '', null, null, null
            );
            Khata_Entry__c payment = [
                SELECT Applied_To_Entry__c
                FROM Khata_Entry__c
                WHERE Id = :paymentId
            ];
            System.assertEquals(oldestPurchase, payment.Applied_To_Entry__c);

            List<KhataController.PaymentPurchaseOption> options =
                KhataController.getOpenPurchases(contact.Id);
            System.assertEquals(2, options.size());
            System.assertEquals(oldestPurchase, options[0].entryId);
            System.assertEquals(800, options[0].remainingAmount);
            System.assertEquals(newerPurchase, options[1].entryId);
            System.assertEquals(500, options[1].remainingAmount);
        }
    }

    @IsTest
    static void rejectsPaymentWhenCustomerHasNoDueBalance() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('No Due Payment Borrower', null);
            Boolean rejectedPayment = false;
            try {
                KhataController.createEntry(
                    contact.Id, 'Payment', 100, Date.today(), null, '', '', null, null, null
                );
            } catch (AuraHandledException ex) {
                rejectedPayment = true;
            }
            System.assert(
                rejectedPayment,
                'A payment must not be recorded when the customer has no amount due.'
            );
            System.assertEquals(
                0,
                [SELECT COUNT() FROM Khata_Entry__c WHERE Borrower__c = :contact.Id]
            );

            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'No Due Payment');
            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(0, data.borrowers[0].balance);
            System.assertEquals(0, data.outstanding);
        }
    }

    @IsTest
    static void internalSummaryShowsMonthlyCreditSalesAndSavedUpiId() {
        System.runAs(getStaffUser()) {
            Contact topSpender = createBorrower('Top Spender', null);
            Contact otherSpender = createBorrower('Other Spender', null);
            KhataController.createEntry(
                topSpender.Id, 'Credit Sale', 1200, Date.today(), null,
                'This month purchase', '', null, null, null
            );
            KhataController.createEntry(
                topSpender.Id, 'Credit Sale', 5000, Date.today().toStartOfMonth().addDays(-1), null,
                'Previous month purchase', '', null, null, null
            );
            KhataController.createEntry(
                otherSpender.Id, 'Credit Sale', 1000, Date.today(), null,
                'Current purchase', '', null, null, null
            );
            KhataController.createEntry(
                otherSpender.Id, 'Payment', 900, Date.today(), null, '', '', null, null, null
            );

            KhataController.saveUpiId('  wines@upi  ');
            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Top Spender');
            System.assertEquals('Top Spender', data.customerOfMonthName);
            System.assertEquals(1200, data.customerOfMonthAmount);
            System.assertEquals('wines@upi', data.upiId);

            KhataController.saveUpiId('');
            data = KhataController.getDashboard(null, null, 'Top Spender');
            System.assertEquals(null, data.upiId);
        }
    }

    @IsTest
    static void priorAdvancePaymentClosesLaterCredit() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Advance Payment Borrower', null);
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today().addDays(-2), null,
                'Original purchase', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Payment', 1000, Date.today().addDays(-1), null, '', '', null, null, null
            );
            insert new Khata_Entry__c(
                Borrower__c = contact.Id,
                Entry_Type__c = 'Payment',
                Amount__c = 500,
                Transaction_Date__c = Date.today().addDays(-1)
            );
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 500, Date.today(), null,
                'Later purchase', '', null, null, null
            );

            System.assertEquals(
                0,
                KhataController.getOpenPurchases(contact.Id).size(),
                'An earlier advance payment should clear a later purchase.'
            );
            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Advance Payment');
            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(0, data.borrowers[0].balance);
            System.assertEquals(null, data.borrowers[0].oldestCreditDate);
        }
    }

    @IsTest
    static void ledgerShowsMostRecentlyCreatedEntryFirst() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Ledger Order Borrower', null);
            Id olderCreatedSale = KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today(), null,
                'Newer transaction date', '', null, null, null
            );
            Id newerCreatedPayment = KhataController.createEntry(
                contact.Id, 'Payment', 100, Date.today().addDays(-1), null, '', '', null, null, null
            );
            Test.setCreatedDate(olderCreatedSale, DateTime.newInstanceGmt(2025, 1, 1, 0, 0, 0));
            Test.setCreatedDate(newerCreatedPayment, DateTime.newInstanceGmt(2025, 1, 2, 0, 0, 0));

            List<Khata_Entry__c> ledger = KhataController.getLedger(contact.Id);
            System.assertEquals(newerCreatedPayment, ledger[0].Id);
            System.assertEquals(olderCreatedSale, ledger[1].Id);
        }
    }

    @IsTest
    static void agesUnallocatedPaymentsOldestFirstAndFlagsHighBalance() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Aging Borrower', null);
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 7000, Date.today().addDays(-10), Date.today().addDays(-8),
                'Older sale', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today().addDays(-3), null,
                'No due sale', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Payment', 3000, Date.today(), null, '', '', null, null, null
            );

            KhataController.DashboardData data = KhataController.getDashboard(null, null, 'Aging');
            System.assertEquals(5000, data.outstanding);
            System.assertEquals(4000, data.age8To30);
            System.assertEquals(1000, data.noDue);
            System.assertEquals(true, data.borrowers[0].highBalance);
            System.assertEquals(Date.today(), data.borrowers[0].lastPaymentDate);
            System.assertEquals(3000, data.borrowers[0].lastPaymentAmount);
            System.assertEquals(Date.today().addDays(-10), data.borrowers[0].oldestCreditDate);
            System.assertEquals(Date.today().addDays(-8), data.borrowers[0].earliestDueDate);
            System.assertEquals(4000, data.borrowers[0].earliestDueAmount);
        }
    }

    @IsTest
    static void oldestUnpaidCreditIsSeparateFromNextDueDate() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Oldest Due Borrower', null);
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 1000, Date.today().addDays(-20), Date.today().addDays(30),
                'Older credit', '', null, null, null
            );
            KhataController.createEntry(
                contact.Id, 'Credit Sale', 500, Date.today().addDays(-2), Date.today().addDays(-5),
                'Newer credit', '', null, null, null
            );

            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Oldest Due');

            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(Date.today().addDays(-20), data.borrowers[0].oldestCreditDate);
            System.assertEquals(1000, data.borrowers[0].oldestCreditBalance);
            System.assertEquals(Date.today().addDays(-5), data.borrowers[0].earliestDueDate);
            System.assertEquals(500, data.borrowers[0].earliestDueAmount);
        }
    }

    @IsTest
    static void searchIncludesCustomersWithNoTransactions() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Zero Balance Customer', '9876543210');
            KhataController.DashboardData data =
                KhataController.getDashboard(null, null, 'Zero Balance');
            System.assertEquals(1, data.borrowers.size());
            System.assertEquals(contact.Id, data.borrowers[0].contactId);
            System.assertEquals(0, data.borrowers[0].balance);
        }
    }

    @IsTest
    static void preventsInvalidAdjustment() {
        System.runAs(getStaffUser()) {
            Contact contact = createBorrower('Invalid', null);
            Boolean threw = false;
            try {
                KhataController.createEntry(
                    contact.Id, 'Adjustment', 10, Date.today(), null, '', '', null, null, null
                );
            } catch (AuraHandledException ex) {
                threw = true;
            }
            System.assert(threw, 'Expected adjustment validation');
        }
    }

    @IsTest
    static void savesBorrowerFindsDuplicateAndReadsAssistantSummary() {
        System.runAs(getStaffUser()) {
            Test.startTest();
            KhataController.BorrowerResult saved = KhataController.saveBorrower(
                null, 'Test', 'Borrower', '9876543210', 'Test Village', 35, 'Hindi', 500, 'Rice',
                null, null
            );
            System.assertNotEquals(null, saved.contactId);
            System.assertEquals(1, KhataController.findContacts('98765 43210').size());
            System.assertEquals(
                1,
                [SELECT COUNT() FROM Khata_Entry__c WHERE Borrower__c = :saved.contactId]
            );
            Contact savedContact = [
                SELECT Age__c, Village_Area__c
                FROM Contact
                WHERE Id = :saved.contactId
            ];
            System.assertEquals(35, savedContact.Age__c);
            System.assertEquals('Test Village', savedContact.Village_Area__c);

            KhataAssistantActions.Request request = new KhataAssistantActions.Request();
            request.questionType = 'summary';
            request.borrowerContactId = saved.contactId;
            KhataAssistantActions.Response response =
                KhataAssistantActions.summarize(new List<KhataAssistantActions.Request>{ request })[0];
            System.assertNotEquals(null, response.answer);
            Test.stopTest();
        }
    }

    @IsTest
    static void savesCustomerWithoutPhone() {
        System.runAs(getStaffUser()) {
            KhataController.BorrowerResult saved = KhataController.saveBorrower(
                null, 'Test', 'No Phone', null, 'Test Village', null, null, null, null, null, null
            );
            Contact savedContact = [
                SELECT MobilePhone, Normalized_Mobile__c, Village_Area__c, Age__c
                FROM Contact
                WHERE Id = :saved.contactId
            ];
            System.assertEquals(null, savedContact.MobilePhone);
            System.assertEquals(null, savedContact.Normalized_Mobile__c);
            System.assertEquals('Test Village', savedContact.Village_Area__c);
            System.assertEquals(null, savedContact.Age__c);
        }
    }
}
