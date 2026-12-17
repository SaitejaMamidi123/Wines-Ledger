public without sharing class KhataContactEditService {
    public static void updateKhataContact(Contact contact) {
        if (contact == null || contact.Id == null) {
            throw new AuraHandledException('Khata customer not found. Refresh and try again.');
        }

        List<Contact> eligibleContacts = [
            SELECT Id
            FROM Contact
            WHERE Id = :contact.Id AND Khata_Customer__c = true
            LIMIT 1
        ];
        if (eligibleContacts.isEmpty()) {
            throw new AuraHandledException('Khata customer not found. Refresh and try again.');
        }

        Contact updateRecord = new Contact(
            Id = contact.Id,
            FirstName = contact.FirstName,
            LastName = contact.LastName,
            MobilePhone = contact.MobilePhone,
            Normalized_Mobile__c = contact.Normalized_Mobile__c,
            Village_Area__c = contact.Village_Area__c,
            Age__c = contact.Age__c,
            Preferred_Language__c = contact.Preferred_Language__c
        );
        Database.update(updateRecord, AccessLevel.SYSTEM_MODE);
    }
}
