public with sharing class KhataShareController {
    public String upi { get; private set; }
    public String draft { get; private set; }

    private static String money(Decimal amount) {
        return '₹' + String.valueOf(amount.setScale(2));
    }

    private static String balanceDraft(KhataController.DashboardRow row, Khata_Entry__c sale, Decimal prior,
                                       KhataController.DashboardData data, Boolean te) {
        List<String> lines = new List<String>{
            te ? 'నమస్కారం ' + row.name + ' గారు,' : 'Hello ' + row.name + ',', '',
            te ? 'Nyavanandi Winesలో మీ ఖాతా వివరాలు:' : 'Here is your account update from Nyavanandi Wines:'
        };
        if (sale != null) {
            Decimal afterSale = prior + sale.Amount__c;
            lines.add((te ? 'తాజా అరువు' : 'Latest credit') + ' (' + String.valueOf(sale.Transaction_Date__c) + '): ' + money(sale.Amount__c));
            lines.add((te ? 'మునుపటి బాకీ: ' : 'Previous balance: ') + money(prior));
            lines.add((te ? 'అరువు తర్వాత మొత్తం బాకీ: ' : 'Total due after credit: ') + money(afterSale));
            if (row.balance != afterSale) {
                lines.add((te ? 'ప్రస్తుత బాకీ: ' : 'Current total due: ') + money(row.balance));
            }
        } else {
            lines.add((te ? 'ప్రస్తుత బాకీ: ' : 'Current total due: ') + money(row.balance));
        }
        if (row.overdue > 0) lines.add((te ? 'ఇందులో గడువు దాటిన బాకీ: ' : 'Overdue portion of current balance: ') + money(row.overdue));
        lines.add((te ? 'తేదీ: ' : 'As of: ') + System.now().format('yyyy-MM-dd', 'Asia/Kolkata'));
        lines.add('');
        if (String.isNotBlank(data.upiId)) {
            lines.add(te ? 'చెల్లించడానికి మా QR కోడ్ స్కాన్ చేయండి లేదా ఈ UPI ID వాడండి:' : 'To pay, scan our QR code or use this UPI ID:');
            lines.add(data.upiId);
            lines.add('');
        }
        lines.add(te ? 'ఇప్పటికే చెల్లించి ఉంటే, దయచేసి చెల్లింపు వివరాలు పంపండి. ఖాతాలో ఏదైనా తేడా ఉంటే మాకు తెలియజేయండి.' : 'If you have already paid, please share the payment reference so we can check our records. If anything looks incorrect, please let us know.');
        lines.add('');
        lines.add(te ? 'ధన్యవాదాలు,' : 'Thank you,');
        lines.add(data.senderName);
        lines.add('Nyavanandi Wines');
        return String.join(lines, '\n');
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

    public String getReportJson() {
        Id staffId = UserInfo.getUserId();
        if ([SELECT count() FROM PermissionSetAssignment WHERE AssigneeId = :staffId
             AND PermissionSet.Name = 'Village_Shop_Khata_Staff' AND IsActive = true] == 0) {
            return '';
        }
        return JSON.serialize(KhataController.getCustomerReport());
    }

    public KhataShareController() {
        Map<String, String> params = ApexPages.currentPage().getParameters();
        String mode = params.get('mode');
        if (mode != 'balance' && mode != 'qr') return;
        Id customer;
        Long timestamp;
        try {
            customer = Id.valueOf(params.get('cid'));
            timestamp = Long.valueOf(params.get('ts'));
        } catch (Exception invalidLink) {
            return;
        }
        Long age = DateTime.now().getTime() - timestamp;
        if (age < -60000 || age > 600000) return;
        // The URL is not an authorization credential. Recheck access and the current balance.
        KhataController.DashboardData data = KhataController.getDashboard(null, null, null);
        if (String.isBlank(data.upiId)) return;
        for (KhataController.DashboardRow row : data.borrowers) {
            if (row.contactId != customer || row.balance <= 0) continue;
            upi = data.upiId;
            if (mode == 'balance') {
                Decimal prior = row.balance;
                Khata_Entry__c sale;
                for (Khata_Entry__c entry : [
                    SELECT Amount__c, Transaction_Date__c, Entry_Type__c, Adjustment_Direction__c
                    FROM Khata_Entry__c WHERE Borrower__c = :customer WITH USER_MODE
                    ORDER BY CreatedDate DESC, Transaction_Date__c DESC, Id DESC
                ]) {
                    prior -= signedAmount(entry);
                    if (entry.Entry_Type__c == 'Credit Sale') {
                        sale = entry;
                        break;
                    }
                }
                draft = balanceDraft(row, sale, prior, data, params.get('lang') == 'te');
            }
            return;
        }
    }
}
