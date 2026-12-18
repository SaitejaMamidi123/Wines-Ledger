public with sharing class KhataShareController {
    public String upi { get; private set; }
    public String draft { get; private set; }

    private static String money(Decimal amount) {
        return '₹' + String.valueOf(amount.setScale(2));
    }

    private static String balanceDraft(KhataController.DashboardRow row, Khata_Entry__c entry,
                                       KhataController.DashboardData data, Boolean te) {
        List<String> lines = new List<String>{
            te ? 'నమస్కారం ' + row.name + ' గారు,' : 'Hello ' + row.name + ',', '',
            te ? 'Nyavanandi Winesలో మీ ఖాతా వివరాలు:' : 'Here is your account update from Nyavanandi Wines:'
        };
        String kind = entry?.Entry_Type__c;
        Decimal total = row.balance;
        Decimal value = entry?.Amount__c;
        Decimal prior = entry == null ? total : total - KhataController.signedAmount(entry);
        Boolean decrease = entry?.Adjustment_Direction__c == 'Decrease';
        String dateLabel = ' (' + String.valueOf(entry?.Transaction_Date__c) + '): ';
        if (kind == 'Payment') {
          lines.add((te ? 'మీ చెల్లింపు అందింది' : 'Payment received') + dateLabel + money(value));
        } else if (kind == 'Credit Sale') {
          lines.add((te ? 'తాజా క్రెడిట్' : 'Latest credit') + dateLabel + money(value));
        } else if (kind == 'Adjustment') {
          String label = decrease
            ? (te ? 'సవరణతో తగ్గిన బాకీ' : 'Balance correction – decrease')
            : (te ? 'సవరణతో పెరిగిన బాకీ' : 'Balance correction – increase');
          lines.add(label + dateLabel + money(value));
        } else if (kind == 'Opening Balance') {
          lines.add((te ? 'ప్రారంభ బాకీ' : 'Opening balance') + dateLabel + money(value));
        }
        if (kind == 'Payment' || kind == 'Credit Sale' || kind == 'Adjustment') {
          lines.add((te ? 'మునుపటి బాకీ: ' : 'Previous balance: ') + money(prior));
        }
        if (total == 0) {
          lines.add(te ? 'మీ బాకీ పూర్తిగా తీరింది. ప్రస్తుతం ఎలాంటి బాకీ లేదు.' : 'Your balance is now fully cleared. Nothing is due.');
        } else if (kind == 'Payment') {
          lines.add((te ? 'ఇంకా చెల్లించవలసిన బాకీ: ' : 'Remaining balance: ') + money(total));
        } else {
          lines.add((te ? 'మొత్తం చెల్లించవలసిన బాకీ: ' : 'Total amount due: ') + money(total));
        }
        if (row.overdue > 0) lines.add((te ? 'ఇందులో గడువు దాటిన బాకీ: ' : 'Overdue portion of current balance: ') + money(row.overdue));
        lines.add((te ? 'తేదీ: ' : 'As of: ') + System.now().format('yyyy-MM-dd', 'Asia/Kolkata'));
        lines.add('');
        if (String.isNotBlank(data.upiId)) {
            lines.add(te ? 'చెల్లించడానికి మా QR కోడ్ స్కాన్ చేయండి లేదా ఈ UPI ID వాడండి:' : 'To pay, scan our QR code or use this UPI ID:');
            lines.add(data.upiId);
            lines.add('');
        }
        if (kind == 'Payment' || kind == 'Adjustment') {
            lines.add(te ? 'ఖాతాలో ఏదైనా తేడా ఉంటే దయచేసి మాకు తెలియజేయండి.' : 'Please let us know if anything looks incorrect.');
        } else lines.add(te ? 'ఇప్పటికే చెల్లించి ఉంటే, దయచేసి చెల్లింపు వివరాలు పంపండి. ఖాతాలో ఏదైనా తేడా ఉంటే మాకు తెలియజేయండి.' : 'If you have already paid, please share the payment reference so we can check our records. If anything looks incorrect, please let us know.');
        lines.add('');
        lines.add(te ? 'ధన్యవాదాలు,' : 'Thank you,');
        lines.add(data.senderName);
        lines.add('Nyavanandi Wines');
        return String.join(lines, '\n');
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
                List<Khata_Entry__c> latest = [
                    SELECT Amount__c, Transaction_Date__c, Entry_Type__c, Adjustment_Direction__c
                    FROM Khata_Entry__c WHERE Borrower__c = :customer WITH USER_MODE
                    ORDER BY CreatedDate DESC, Transaction_Date__c DESC, Id DESC LIMIT 1
                ];
                draft = balanceDraft(row, latest.isEmpty() ? null : latest[0], data, params.get('lang') == 'te');
            }
            return;
        }
    }
}
