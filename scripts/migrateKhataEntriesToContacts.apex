List<Khata_Entry__c> entriesToMove = [
    SELECT Id, Khata_Account__r.Borrower__c
    FROM Khata_Entry__c
    WHERE Borrower__c = null
];
List<Khata_Account__c> accounts = [
    SELECT Borrower__c
    FROM Khata_Account__c
    WHERE Borrower__c != null
];

Set<Id> borrowerIds = new Set<Id>();
for (Khata_Account__c account : accounts) {
    borrowerIds.add(account.Borrower__c);
}
for (Khata_Entry__c entry : entriesToMove) {
    if (entry.Khata_Account__r == null || entry.Khata_Account__r.Borrower__c == null) {
        System.assert(false, 'A ledger entry has no borrower Contact. Stop and review the data.');
    }
    entry.Borrower__c = entry.Khata_Account__r.Borrower__c;
    borrowerIds.add(entry.Borrower__c);
}

if (!entriesToMove.isEmpty()) {
    update entriesToMove;
}

List<Contact> borrowersToMark = [
    SELECT Id, Khata_Customer__c
    FROM Contact
    WHERE Id IN :borrowerIds AND Khata_Customer__c = false
];
for (Contact borrower : borrowersToMark) {
    borrower.Khata_Customer__c = true;
}
if (!borrowersToMark.isEmpty()) {
    update borrowersToMark;
}

System.debug(
    LoggingLevel.INFO,
    'Khata migration complete: linked ' + entriesToMove.size() +
    ' ledger entries and marked ' + borrowersToMark.size() + ' borrower Contacts.'
);
