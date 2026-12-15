trigger KhataEntryValidation on Khata_Entry__c (before insert, before update) {
    for (Khata_Entry__c entry : Trigger.new) {
        if (entry.Amount__c == null || entry.Amount__c <= 0) entry.addError('Amount must be greater than ₹0.');
        if (entry.Entry_Type__c == 'Adjustment' && (String.isBlank(entry.Adjustment_Reason__c) || String.isBlank(entry.Adjustment_Direction__c))) {
            entry.addError('Adjustments require a direction and a reason.');
        }
    }
}
