public with sharing class KhataController {
    private static final Decimal HIGH_BALANCE = 5000;

    public class DashboardRow {
        @AuraEnabled public Id contactId;
        @AuraEnabled public String name;
        @AuraEnabled public String mobile;
        @AuraEnabled public String village;
        @AuraEnabled public Decimal balance;
        @AuraEnabled public Integer activityCount;
        @AuraEnabled public Decimal totalCredit;
        @AuraEnabled public Date lastPaymentDate;
        @AuraEnabled public Decimal lastPaymentAmount;
        @AuraEnabled public Date oldestCreditDate;
        @AuraEnabled public Decimal oldestCreditBalance;
        @AuraEnabled public Date earliestDueDate;
        @AuraEnabled public Decimal earliestDueAmount;
        @AuraEnabled public Decimal overdue;
        @AuraEnabled public Decimal noDue;
        @AuraEnabled public Decimal age1To7;
        @AuraEnabled public Decimal age8To30;
        @AuraEnabled public Decimal ageOver30;
        @AuraEnabled public Integer overdueDays;
        @AuraEnabled public Boolean highBalance;
    }

    public class ActivityRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String borrower;
        @AuraEnabled public String type;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Date transactionDate;
        @AuraEnabled public String description;
    }

    public class DashboardData {
        @AuraEnabled public String senderName;
        @AuraEnabled public String upiId;
        @AuraEnabled public Decimal outstanding;
        @AuraEnabled public Decimal overdue;
        @AuraEnabled public Decimal noDue;
        @AuraEnabled public Decimal age1To7;
        @AuraEnabled public Decimal age8To30;
        @AuraEnabled public Decimal ageOver30;
        @AuraEnabled public Decimal collections;
        @AuraEnabled public String customerOfMonthName;
        @AuraEnabled public Decimal customerOfMonthAmount;
        @AuraEnabled public List<DashboardRow> borrowers = new List<DashboardRow>();
        @AuraEnabled public List<ActivityRow> activity = new List<ActivityRow>();
    }

    public class BorrowerResult {
        @AuraEnabled public Id contactId;
        @AuraEnabled public String duplicateMessage;
    }

    public class ContactEditDetails {
        @AuraEnabled public Id contactId;
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String mobile;
        @AuraEnabled public String village;
        @AuraEnabled public Decimal age;
        @AuraEnabled public String language;
    }

    public class PaymentPurchaseOption {
        @AuraEnabled public Id entryId;
        @AuraEnabled public Date transactionDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal remainingAmount;
    }

    public class ReportEntry {
        @AuraEnabled public String entryType;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Date transactionDate;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public String description;
        @AuraEnabled public String notes;
        @AuraEnabled public String adjustmentDirection;
        @AuraEnabled public String adjustmentReason;
        @AuraEnabled public Id appliedToEntryId;
    }

    public class ReportCustomer {
        @AuraEnabled public Id contactId;
        @AuraEnabled public String name;
        @AuraEnabled public String mobile;
        @AuraEnabled public Decimal dueAmount = 0;
        @AuraEnabled public List<ReportEntry> entries = new List<ReportEntry>();
    }

    private static Decimal signedAmount(Khata_Entry__c entry) {
        if (
            entry.Entry_Type__c == 'Payment' ||
            (entry.Entry_Type__c == 'Adjustment' && entry.Adjustment_Direction__c == 'Decrease')
        ) {
            return -entry.Amount__c;
        }
        return entry.Amount__c;
    }

    private static String normalizeMobile(String mobile) {
        if (String.isBlank(mobile)) {
            return null;
        }
        String digits = mobile.replaceAll('[^0-9]', '');
        if (digits.length() == 12 && digits.startsWith('91')) {
            return digits.substring(2);
        }
        if (digits.length() == 11 && digits.startsWith('0')) {
            return digits.substring(1);
        }
        return digits;
    }

    private static void requireKhataStaff() {
        List<PermissionSetAssignment> assignments = [
            SELECT Id
            FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'Village_Shop_Khata_Staff'
                AND AssigneeId = :UserInfo.getUserId()
                AND Assignee.IsActive = true
            LIMIT 1
        ];
        if (assignments.isEmpty()) {
            throw new AuraHandledException('Only active Khata staff can edit customer contacts.');
        }
    }

    @TestVisible
    private static String entryNotificationBody(
        String customerName,
        String entryType,
        Decimal amount,
        String adjustmentDirection
    ) {
        String amountText = '₹' + String.valueOf(amount);
        if (entryType == 'Payment') {
            return 'Payment made by ' + customerName + ': ' + amountText;
        }
        if (entryType == 'Credit Sale') {
            return 'Credit taken by ' + customerName + ': ' + amountText;
        }
        if (entryType == 'Opening Balance') {
            return 'Opening balance for ' + customerName + ': ' + amountText;
        }
        if (entryType == 'Adjustment') {
            String action = adjustmentDirection == 'Decrease' ? 'reduced' : 'increased';
            return 'Balance ' + action + ' for ' + customerName + ': ' + amountText;
        }
        return entryType + ' for ' + customerName + ': ' + amountText;
    }

    @TestVisible
    private static String customerNotificationBody(String customerName) {
        return 'New customer added: ' + customerName;
    }

    private static Boolean increasesBalance(Khata_Entry__c entry) {
        return entry.Entry_Type__c == 'Credit Sale' ||
            entry.Entry_Type__c == 'Opening Balance' ||
            (entry.Entry_Type__c == 'Adjustment' && entry.Adjustment_Direction__c == 'Increase');
    }

    private static Boolean decreasesBalance(Khata_Entry__c entry) {
        return entry.Entry_Type__c == 'Payment' ||
            (entry.Entry_Type__c == 'Adjustment' && entry.Adjustment_Direction__c == 'Decrease');
    }

    private static Map<Id, Decimal> calculateRemainingByEntry(List<Khata_Entry__c> entries) {
        List<Khata_Entry__c> balanceIncreases = new List<Khata_Entry__c>();
        Map<Id, Decimal> remainingByEntry = new Map<Id, Decimal>();
        Decimal unappliedDecreases = 0;

        for (Khata_Entry__c entry : entries) {
            if (increasesBalance(entry)) {
                balanceIncreases.add(entry);
                Decimal remaining = entry.Amount__c;
                if (unappliedDecreases > 0) {
                    Decimal applied = unappliedDecreases < remaining
                        ? unappliedDecreases
                        : remaining;
                    remaining -= applied;
                    unappliedDecreases -= applied;
                }
                remainingByEntry.put(entry.Id, remaining);
            }
            if (!decreasesBalance(entry)) {
                continue;
            }

            Decimal amountToApply = entry.Amount__c;
            if (
                entry.Entry_Type__c == 'Payment' &&
                entry.Applied_To_Entry__c != null &&
                remainingByEntry.containsKey(entry.Applied_To_Entry__c)
            ) {
                Decimal targetRemaining = remainingByEntry.get(entry.Applied_To_Entry__c);
                Decimal applied = amountToApply < targetRemaining
                    ? amountToApply
                    : targetRemaining;
                remainingByEntry.put(entry.Applied_To_Entry__c, targetRemaining - applied);
                amountToApply -= applied;
            }
            for (Khata_Entry__c balanceIncrease : balanceIncreases) {
                if (amountToApply <= 0) {
                    break;
                }
                Decimal remaining = remainingByEntry.get(balanceIncrease.Id);
                if (remaining <= 0) {
                    continue;
                }
                Decimal applied = amountToApply < remaining ? amountToApply : remaining;
                remainingByEntry.put(balanceIncrease.Id, remaining - applied);
                amountToApply -= applied;
            }
            unappliedDecreases += amountToApply;
        }
        return remainingByEntry;
    }

    private static Map<Id, List<Khata_Entry__c>> entriesByBorrower(Set<Id> contactIds) {
        Map<Id, List<Khata_Entry__c>> entriesByContact = new Map<Id, List<Khata_Entry__c>>();
        for (Khata_Entry__c entry : [
            SELECT Id, Borrower__c, Entry_Type__c, Amount__c, Due_Date__c, Transaction_Date__c,
                Description__c, Adjustment_Direction__c, Applied_To_Entry__c, CreatedDate
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds
            WITH USER_MODE
            ORDER BY Transaction_Date__c ASC, CreatedDate ASC
        ]) {
            if (!entriesByContact.containsKey(entry.Borrower__c)) {
                entriesByContact.put(entry.Borrower__c, new List<Khata_Entry__c>());
            }
            entriesByContact.get(entry.Borrower__c).add(entry);
        }
        return entriesByContact;
    }

    @AuraEnabled
    public static DashboardData getDashboard(Date periodStart, Date periodEnd, String searchTerm) {
        DashboardData data = new DashboardData();
        data.senderName = UserInfo.getName();
        List<Nyavanandi_Payment_Settings__c> runtimeSettings = [
            SELECT UPI_ID__c
            FROM Nyavanandi_Payment_Settings__c
            WHERE Config_Key__c = 'ORG_DEFAULT'
            WITH USER_MODE
            LIMIT 1
        ];
        if (!runtimeSettings.isEmpty()) {
            data.upiId = String.isBlank(runtimeSettings[0].UPI_ID__c)
                ? null
                : runtimeSettings[0].UPI_ID__c.trim();
        } else {
            List<Khata_Payment_Settings__mdt> settings = [
                SELECT UPI_ID__c
                FROM Khata_Payment_Settings__mdt
                WHERE DeveloperName = 'Default'
                WITH SYSTEM_MODE
                LIMIT 1
            ];
            if (!settings.isEmpty() && String.isNotBlank(settings[0].UPI_ID__c)) {
                data.upiId = settings[0].UPI_ID__c.trim();
            }
        }
        data.outstanding = 0;
        data.overdue = 0;
        data.noDue = 0;
        data.age1To7 = 0;
        data.age8To30 = 0;
        data.ageOver30 = 0;
        data.collections = 0;
        data.customerOfMonthAmount = 0;

        if (periodStart == null) {
            periodStart = Date.today().toStartOfMonth();
        }
        if (periodEnd == null) {
            periodEnd = Date.today();
        }

        Date monthStart = Date.today().toStartOfMonth();
        Date monthEnd = Date.today();
        List<AggregateResult> topSpenders = [
            SELECT Borrower__c, SUM(Amount__c) monthlySpend
            FROM Khata_Entry__c
            WHERE Entry_Type__c = 'Credit Sale'
                AND Borrower__c != null
                AND Transaction_Date__c >= :monthStart
                AND Transaction_Date__c <= :monthEnd
            WITH USER_MODE
            GROUP BY Borrower__c
            ORDER BY SUM(Amount__c) DESC
            LIMIT 1
        ];
        if (!topSpenders.isEmpty()) {
            Id topSpenderId = (Id) topSpenders[0].get('Borrower__c');
            List<Contact> topSpender = [
                SELECT Name
                FROM Contact
                WHERE Id = :topSpenderId
                WITH USER_MODE
                LIMIT 1
            ];
            if (!topSpender.isEmpty()) {
                data.customerOfMonthName = topSpender[0].Name;
                data.customerOfMonthAmount = (Decimal) topSpenders[0].get('monthlySpend');
            }
        }

        String likeTerm = '%' + (String.isBlank(searchTerm) ? '' : searchTerm.trim()) + '%';
        String mobileDigits = String.isBlank(searchTerm) ? '' : searchTerm.replaceAll('[^0-9]', '');
        String mobileTerm = String.isBlank(searchTerm)
            ? '%'
            : (String.isBlank(mobileDigits) ? '!no-match!' : '%' + mobileDigits + '%');
        List<Contact> contacts = [
            SELECT Id, Name, MobilePhone, Normalized_Mobile__c, Village_Area__c
            FROM Contact
            WHERE Khata_Customer__c = true
                AND (
                    Name LIKE :likeTerm
                    OR MobilePhone LIKE :likeTerm
                    OR Normalized_Mobile__c LIKE :mobileTerm
                    OR Village_Area__c LIKE :likeTerm
                )
            WITH USER_MODE
            ORDER BY Name
            LIMIT 500
        ];
        Set<Id> contactIds = new Map<Id, Contact>(contacts).keySet();
        Map<Id, List<Khata_Entry__c>> entriesByContact = entriesByBorrower(contactIds);

        for (Contact contact : contacts) {
            DashboardRow row = new DashboardRow();
            row.contactId = contact.Id;
            row.name = contact.Name;
            row.mobile = contact.MobilePhone;
            row.village = contact.Village_Area__c;
            row.balance = 0;
            row.activityCount = 0;
            row.totalCredit = 0;
            row.lastPaymentAmount = 0;
            row.oldestCreditBalance = 0;
            row.earliestDueAmount = 0;
            row.overdue = 0;
            row.noDue = 0;
            row.age1To7 = 0;
            row.age8To30 = 0;
            row.ageOver30 = 0;
            row.overdueDays = 0;

            List<Khata_Entry__c> entries = entriesByContact.get(contact.Id);
            if (entries == null) {
                entries = new List<Khata_Entry__c>();
            }
            List<Khata_Entry__c> balanceIncreases = new List<Khata_Entry__c>();

            for (Khata_Entry__c entry : entries) {
                row.activityCount++;
                row.balance += signedAmount(entry);
                if (entry.Entry_Type__c == 'Credit Sale' || entry.Entry_Type__c == 'Opening Balance') {
                    row.totalCredit += entry.Amount__c;
                }
                if (increasesBalance(entry)) {
                    balanceIncreases.add(entry);
                }
                if (entry.Entry_Type__c == 'Payment') {
                    row.lastPaymentDate = entry.Transaction_Date__c;
                    row.lastPaymentAmount = entry.Amount__c;
                    if (entry.Transaction_Date__c >= periodStart && entry.Transaction_Date__c <= periodEnd) {
                        data.collections += entry.Amount__c;
                    }
                }
            }

            Map<Id, Decimal> remainingByEntry = calculateRemainingByEntry(entries);
            for (Khata_Entry__c balanceIncrease : balanceIncreases) {
                Decimal remaining = remainingByEntry.get(balanceIncrease.Id);
                if (remaining <= 0) {
                    continue;
                }
                if (
                    (balanceIncrease.Entry_Type__c == 'Credit Sale' ||
                    balanceIncrease.Entry_Type__c == 'Opening Balance') &&
                    row.oldestCreditDate == null
                ) {
                    row.oldestCreditDate = balanceIncrease.Transaction_Date__c;
                    row.oldestCreditBalance = remaining;
                }
                if (balanceIncrease.Due_Date__c == null) {
                    row.noDue += remaining;
                } else {
                    if (
                        row.earliestDueDate == null ||
                        balanceIncrease.Due_Date__c < row.earliestDueDate
                    ) {
                        row.earliestDueDate = balanceIncrease.Due_Date__c;
                        row.earliestDueAmount = remaining;
                    } else if (balanceIncrease.Due_Date__c == row.earliestDueDate) {
                        row.earliestDueAmount += remaining;
                    }
                    if (balanceIncrease.Due_Date__c < Date.today()) {
                        Integer daysOverdue = balanceIncrease.Due_Date__c.daysBetween(Date.today());
                        row.overdue += remaining;
                        row.overdueDays = Math.max(row.overdueDays, daysOverdue);
                        if (daysOverdue <= 7) {
                            row.age1To7 += remaining;
                        } else if (daysOverdue <= 30) {
                            row.age8To30 += remaining;
                        } else {
                            row.ageOver30 += remaining;
                        }
                    }
                }
            }

            row.highBalance = row.balance >= HIGH_BALANCE;
            if (row.balance > 0) {
                data.outstanding += row.balance;
                data.overdue += row.overdue;
                data.noDue += row.noDue;
                data.age1To7 += row.age1To7;
                data.age8To30 += row.age8To30;
                data.ageOver30 += row.ageOver30;
            }
            data.borrowers.add(row);
        }

        for (Khata_Entry__c entry : [
            SELECT Id, Entry_Type__c, Amount__c, Transaction_Date__c, Description__c, Borrower__r.Name
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds
            WITH USER_MODE
            ORDER BY Transaction_Date__c DESC, CreatedDate DESC
            LIMIT 20
        ]) {
            ActivityRow activity = new ActivityRow();
            activity.id = entry.Id;
            activity.borrower = entry.Borrower__r.Name;
            activity.type = entry.Entry_Type__c;
            activity.amount = entry.Amount__c;
            activity.transactionDate = entry.Transaction_Date__c;
            activity.description = entry.Description__c;
            data.activity.add(activity);
        }

        for (Integer i = 0; i < data.borrowers.size(); i++) {
            for (Integer j = i + 1; j < data.borrowers.size(); j++) {
                if (data.borrowers[j].balance > data.borrowers[i].balance) {
                    DashboardRow temp = data.borrowers[i];
                    data.borrowers[i] = data.borrowers[j];
                    data.borrowers[j] = temp;
                }
            }
        }
        return data;
    }

    @AuraEnabled
    public static void saveUpiId(String upiId) {
        String normalizedUpiId = String.isBlank(upiId) ? null : upiId.trim();
        if (normalizedUpiId != null && normalizedUpiId.length() > 128) {
            throw new AuraHandledException('UPI ID must be 128 characters or fewer.');
        }

        List<Nyavanandi_Payment_Settings__c> settings = [
            SELECT Id, Name, Config_Key__c, UPI_ID__c
            FROM Nyavanandi_Payment_Settings__c
            WHERE Config_Key__c = 'ORG_DEFAULT'
            WITH USER_MODE
            LIMIT 1
        ];
        Nyavanandi_Payment_Settings__c setting = settings.isEmpty()
            ? new Nyavanandi_Payment_Settings__c(
                Name = 'Organization Defaults',
                Config_Key__c = 'ORG_DEFAULT'
            )
            : settings[0];
        setting.UPI_ID__c = normalizedUpiId;
        Database.upsert(
            setting,
            Nyavanandi_Payment_Settings__c.Fields.Config_Key__c,
            AccessLevel.USER_MODE
        );
    }

    @AuraEnabled
    public static List<Contact> findContacts(String mobile) {
        if (String.isBlank(mobile)) {
            return new List<Contact>();
        }
        String normalized = normalizeMobile(mobile);
        Set<String> candidates = new Set<String>{ normalized };
        if (normalized != null && normalized.length() == 10) {
            candidates.add('91' + normalized);
            candidates.add('0' + normalized);
        }
        return [
            SELECT Id, Name, MobilePhone, Village_Area__c, Preferred_Language__c
            FROM Contact
            WHERE Normalized_Mobile__c IN :candidates
            WITH USER_MODE
            LIMIT 10
        ];
    }

    @AuraEnabled
    public static ContactEditDetails getContactDetails(Id contactId) {
        requireKhataStaff();
        if (contactId == null) {
            throw new AuraHandledException('Select a customer to edit.');
        }

        List<Contact> contacts = [
            SELECT Id, FirstName, LastName, MobilePhone, Village_Area__c,
                Age__c, Preferred_Language__c
            FROM Contact
            WHERE Id = :contactId AND Khata_Customer__c = true
            WITH USER_MODE
            LIMIT 1
        ];
        if (contacts.isEmpty()) {
            throw new AuraHandledException('Khata customer not found. Refresh and try again.');
        }

        ContactEditDetails details = new ContactEditDetails();
        details.contactId = contacts[0].Id;
        details.firstName = contacts[0].FirstName;
        details.lastName = contacts[0].LastName;
        details.mobile = contacts[0].MobilePhone;
        details.village = contacts[0].Village_Area__c;
        details.age = contacts[0].Age__c;
        details.language = contacts[0].Preferred_Language__c;
        return details;
    }

    @AuraEnabled
    public static void saveContactDetails(
        Id contactId,
        String firstName,
        String lastName,
        String mobile,
        String village,
        Decimal age,
        String language
    ) {
        requireKhataStaff();
        if (contactId == null || String.isBlank(lastName)) {
            throw new AuraHandledException('Customer name is required.');
        }
        if (age != null && (age < 0 || age > 120 || age != age.round(System.RoundingMode.DOWN))) {
            throw new AuraHandledException('Age must be a whole number between 0 and 120.');
        }
        if (
            String.isNotBlank(language) &&
            !new Set<String>{ 'Hindi', 'English', 'Other' }.contains(language)
        ) {
            throw new AuraHandledException('Select a valid preferred language.');
        }

        if (
            !Schema.SObjectType.Contact.fields.FirstName.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.LastName.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.MobilePhone.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.Village_Area__c.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.Age__c.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.Preferred_Language__c.isUpdateable() ||
            !Schema.SObjectType.Contact.fields.Normalized_Mobile__c.isUpdateable()
        ) {
            throw new AuraHandledException('You do not have field access to edit this customer.');
        }

        List<Contact> contacts = [
            SELECT Id, Khata_Customer__c
            FROM Contact
            WHERE Id = :contactId AND Khata_Customer__c = true
            WITH USER_MODE
            LIMIT 1
        ];
        if (contacts.isEmpty()) {
            throw new AuraHandledException('Khata customer not found. Refresh and try again.');
        }

        String normalizedMobile = normalizeMobile(mobile);
        if (normalizedMobile != null) {
            List<Contact> duplicateContacts = [
                SELECT Id
                FROM Contact
                WHERE Normalized_Mobile__c = :normalizedMobile AND Id != :contactId
                WITH USER_MODE
                LIMIT 1
            ];
            if (!duplicateContacts.isEmpty()) {
                throw new AuraHandledException('This phone number already belongs to another customer.');
            }
        }

        Contact contact = contacts[0];
        contact.FirstName = String.isBlank(firstName) ? null : firstName.trim();
        contact.LastName = lastName.trim();
        contact.MobilePhone = String.isBlank(mobile) ? null : mobile.trim();
        contact.Normalized_Mobile__c = normalizedMobile;
        contact.Village_Area__c = String.isBlank(village) ? null : village.trim();
        contact.Age__c = age;
        contact.Preferred_Language__c = String.isBlank(language) ? null : language;
        KhataContactEditService.updateKhataContact(contact);
    }

    @AuraEnabled
    public static BorrowerResult saveBorrower(
        Id existingContactId,
        String firstName,
        String lastName,
        String mobile,
        String village,
        Decimal age,
        String language,
        Decimal firstSaleAmount,
        String firstSaleDescription,
        Date firstSaleDate,
        Date firstSaleDueDate
    ) {
        if (existingContactId == null && String.isBlank(lastName)) {
            throw new AuraHandledException('Borrower name is required.');
        }
        if (firstSaleAmount != null && firstSaleAmount <= 0) {
            throw new AuraHandledException('First sale amount must be greater than ₹0.');
        }
        if (age != null && (age < 0 || age > 120 || age != age.round(System.RoundingMode.DOWN))) {
            throw new AuraHandledException('Age must be a whole number between 0 and 120.');
        }

        Contact contact;
        Boolean isNewKhataCustomer = existingContactId == null;
        if (existingContactId != null) {
            contact = [
                SELECT Id, Name, MobilePhone, Khata_Customer__c, Village_Area__c,
                    Age__c, Preferred_Language__c
                FROM Contact
                WHERE Id = :existingContactId
                WITH USER_MODE
                LIMIT 1
            ];
            Boolean needsUpdate = false;
            if (!contact.Khata_Customer__c) {
                contact.Khata_Customer__c = true;
                needsUpdate = true;
                isNewKhataCustomer = true;
            }
            if (String.isNotBlank(village)) {
                contact.Village_Area__c = village.trim();
                needsUpdate = true;
            }
            if (age != null) {
                contact.Age__c = age;
                needsUpdate = true;
            }
            if (needsUpdate) {
                Database.update(contact, AccessLevel.USER_MODE);
            }
        } else {
            contact = new Contact(
                FirstName = firstName,
                LastName = lastName,
                MobilePhone = mobile,
                Village_Area__c = String.isBlank(village) ? null : village.trim(),
                Age__c = age,
                Preferred_Language__c = language,
                Normalized_Mobile__c = normalizeMobile(mobile),
                Khata_Customer__c = true
            );
            Database.insert(contact, AccessLevel.USER_MODE);
        }

        if (firstSaleAmount != null) {
            Database.insert(
                new Khata_Entry__c(
                    Borrower__c = contact.Id,
                    Entry_Type__c = 'Credit Sale',
                    Amount__c = firstSaleAmount,
                    Transaction_Date__c = firstSaleDate == null ? Date.today() : firstSaleDate,
                    Due_Date__c = firstSaleDueDate,
                    Description__c = firstSaleDescription
                ),
                AccessLevel.USER_MODE
            );
        }

        if (isNewKhataCustomer) {
            String savedCustomerName = [
                SELECT Name
                FROM Contact
                WHERE Id = :contact.Id
                WITH USER_MODE
                LIMIT 1
            ].Name;
            KhataNotificationService.notifyOtherStaff(
                'New customer',
                customerNotificationBody(savedCustomerName),
                contact.Id
            );
        }

        BorrowerResult result = new BorrowerResult();
        result.contactId = contact.Id;
        return result;
    }

    @AuraEnabled
    public static Id createEntry(
        Id contactId,
        String entryType,
        Decimal amount,
        Date transactionDate,
        Date dueDate,
        String description,
        String notes,
        String adjustmentDirection,
        String adjustmentReason,
        Id appliedToEntryId
    ) {
        if (contactId == null || String.isBlank(entryType) || amount == null || amount <= 0) {
            throw new AuraHandledException('Customer and a positive amount are required.');
        }
        if (entryType == 'Adjustment' && (String.isBlank(adjustmentDirection) || String.isBlank(adjustmentReason))) {
            throw new AuraHandledException('Corrections need a direction and a reason.');
        }
        List<Contact> borrowers = [
            SELECT Id, Name, MobilePhone
            FROM Contact
            WHERE Id = :contactId AND Khata_Customer__c = true
            WITH USER_MODE
            LIMIT 1
            FOR UPDATE
        ];
        if (borrowers.isEmpty()) {
            throw new AuraHandledException('Customer not found. Refresh and try again.');
        }

        Date effectiveDate = transactionDate == null ? Date.today() : transactionDate;
        if (appliedToEntryId != null && entryType != 'Payment') {
            throw new AuraHandledException('Only payments can be applied to a purchase.');
        }
        if (entryType == 'Payment') {
            List<Khata_Entry__c> customerEntries = [
                SELECT Id, Entry_Type__c, Amount__c, Transaction_Date__c,
                    Adjustment_Direction__c, Applied_To_Entry__c, CreatedDate
                FROM Khata_Entry__c
                WHERE Borrower__c = :contactId
                WITH USER_MODE
                ORDER BY Transaction_Date__c ASC, CreatedDate ASC
            ];
            List<Khata_Entry__c> priorEntries = new List<Khata_Entry__c>();
            Decimal currentBalance = 0;
            for (Khata_Entry__c customerEntry : customerEntries) {
                currentBalance += signedAmount(customerEntry);
                if (customerEntry.Transaction_Date__c <= effectiveDate) {
                    priorEntries.add(customerEntry);
                }
            }
            if (currentBalance <= 0) {
                throw new AuraHandledException(
                    'No amount is currently due from this customer. Payment cannot be recorded.'
                );
            }
            if (amount > currentBalance) {
                throw new AuraHandledException(
                    'Payment cannot exceed the current amount due of ₹' +
                    String.valueOf(currentBalance.setScale(2))
                );
            }
            Map<Id, Decimal> remainingByEntry = calculateRemainingByEntry(priorEntries);
            if (appliedToEntryId != null) {
                List<Khata_Entry__c> purchases = [
                    SELECT Id
                    FROM Khata_Entry__c
                    WHERE Id = :appliedToEntryId
                        AND Borrower__c = :contactId
                        AND Entry_Type__c IN ('Credit Sale', 'Opening Balance')
                        AND Transaction_Date__c <= :effectiveDate
                    WITH USER_MODE
                    LIMIT 1
                ];
                if (purchases.isEmpty()) {
                    throw new AuraHandledException('Select an earlier purchase from this customer.');
                }
                if (
                    !remainingByEntry.containsKey(appliedToEntryId) ||
                    remainingByEntry.get(appliedToEntryId) <= 0
                ) {
                    throw new AuraHandledException('This purchase is already paid. Select an open purchase.');
                }
            } else {
                for (Khata_Entry__c priorEntry : priorEntries) {
                    if (
                        (priorEntry.Entry_Type__c == 'Credit Sale' ||
                        priorEntry.Entry_Type__c == 'Opening Balance') &&
                        remainingByEntry.get(priorEntry.Id) > 0
                    ) {
                        appliedToEntryId = priorEntry.Id;
                        break;
                    }
                }
            }
        }

        Khata_Entry__c entry = new Khata_Entry__c(
            Borrower__c = contactId,
            Entry_Type__c = entryType,
            Amount__c = amount,
            Transaction_Date__c = effectiveDate,
            Due_Date__c = dueDate,
            Description__c = description,
            Notes__c = notes,
            Adjustment_Direction__c = adjustmentDirection,
            Adjustment_Reason__c = adjustmentReason,
            Applied_To_Entry__c = appliedToEntryId
        );
        Database.insert(entry, AccessLevel.USER_MODE);
        String notificationTitle = entryType == 'Payment'
            ? 'Payment received'
            : entryType == 'Credit Sale'
                ? 'Credit taken'
                : entryType == 'Opening Balance'
                    ? 'Opening balance recorded'
                    : 'Balance correction';
        KhataNotificationService.notifyOtherStaff(
            notificationTitle,
            entryNotificationBody(borrowers[0].Name, entryType, amount, adjustmentDirection),
            entry.Id
        );
        return entry.Id;
    }

    @AuraEnabled
    public static List<PaymentPurchaseOption> getOpenPurchases(Id contactId) {
        if (contactId == null) {
            throw new AuraHandledException('Select a customer to see open purchases.');
        }
        Date today = Date.today();
        List<Khata_Entry__c> entries = [
            SELECT Id, Entry_Type__c, Amount__c, Transaction_Date__c,
                Adjustment_Direction__c, Applied_To_Entry__c, CreatedDate
            FROM Khata_Entry__c
            WHERE Borrower__c = :contactId AND Transaction_Date__c <= :today
            WITH USER_MODE
            ORDER BY Transaction_Date__c ASC, CreatedDate ASC
        ];
        Map<Id, Decimal> remainingByEntry = calculateRemainingByEntry(entries);
        List<PaymentPurchaseOption> options = new List<PaymentPurchaseOption>();
        for (Khata_Entry__c entry : entries) {
            if (
                entry.Entry_Type__c != 'Credit Sale' &&
                entry.Entry_Type__c != 'Opening Balance'
            ) {
                continue;
            }
            Decimal remaining = remainingByEntry.get(entry.Id);
            if (remaining == null || remaining <= 0) {
                continue;
            }
            PaymentPurchaseOption option = new PaymentPurchaseOption();
            option.entryId = entry.Id;
            option.transactionDate = entry.Transaction_Date__c;
            option.amount = entry.Amount__c;
            option.remainingAmount = remaining;
            options.add(option);
        }
        return options;
    }

    @AuraEnabled
    public static List<Khata_Entry__c> getLedger(Id contactId) {
        return [
            SELECT Id, Name, Entry_Type__c, Amount__c, Transaction_Date__c, Due_Date__c,
                Description__c, Notes__c, Adjustment_Direction__c, Adjustment_Reason__c,
                Applied_To_Entry__c, CreatedDate, CreatedBy.Name, LastModifiedDate, LastModifiedBy.Name
            FROM Khata_Entry__c
            WHERE Borrower__c = :contactId
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Transaction_Date__c DESC
        ];
    }

    @AuraEnabled
    public static Integer sendReportNow() {
        return KhataReportEmail.sendReport();
    }

    @AuraEnabled
    public static List<ReportCustomer> getCustomerReport() {
        List<Contact> contacts = [
            SELECT Id, Name, MobilePhone
            FROM Contact
            WHERE Khata_Customer__c = true
            WITH USER_MODE
            ORDER BY Name
        ];
        List<ReportCustomer> customers = new List<ReportCustomer>();
        Map<Id, ReportCustomer> customerById = new Map<Id, ReportCustomer>();
        Set<Id> contactIds = new Set<Id>();
        for (Contact contact : contacts) {
            ReportCustomer customer = new ReportCustomer();
            customer.contactId = contact.Id;
            customer.name = contact.Name;
            customer.mobile = contact.MobilePhone;
            customers.add(customer);
            customerById.put(contact.Id, customer);
            contactIds.add(contact.Id);
        }
        if (contactIds.isEmpty()) {
            return customers;
        }

        for (Khata_Entry__c entry : [
            SELECT Borrower__c, Entry_Type__c, Amount__c, Transaction_Date__c,
                Due_Date__c, Description__c, Notes__c, Adjustment_Direction__c,
                Adjustment_Reason__c, Applied_To_Entry__c
            FROM Khata_Entry__c
            WHERE Borrower__c IN :contactIds
            WITH USER_MODE
            ORDER BY Borrower__c, Transaction_Date__c ASC, CreatedDate ASC
        ]) {
            ReportCustomer customer = customerById.get(entry.Borrower__c);
            customer.dueAmount += signedAmount(entry);
            ReportEntry reportEntry = new ReportEntry();
            reportEntry.entryType = entry.Entry_Type__c;
            reportEntry.amount = entry.Amount__c;
            reportEntry.transactionDate = entry.Transaction_Date__c;
            reportEntry.dueDate = entry.Due_Date__c;
            reportEntry.description = entry.Description__c;
            reportEntry.notes = entry.Notes__c;
            reportEntry.adjustmentDirection = entry.Adjustment_Direction__c;
            reportEntry.adjustmentReason = entry.Adjustment_Reason__c;
            reportEntry.appliedToEntryId = entry.Applied_To_Entry__c;
            customer.entries.add(reportEntry);
        }
        for (ReportCustomer customer : customers) {
            if (customer.dueAmount < 0) {
                customer.dueAmount = 0;
            }
        }
        return customers;
    }
}
