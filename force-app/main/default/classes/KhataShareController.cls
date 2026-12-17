public with sharing class KhataShareController {
    public String upi { get; private set; }
    public String draft { get; private set; }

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
                draft = 'Hello ' + row.name + ',\n\nYour pending balance at Nyavanandi Wines is ₹' +
                    String.valueOf(row.balance.setScale(2)) + ' as of ' + String.valueOf(Date.today()) +
                    '. If you have any questions about your balance, please contact us.\n\nUPI ID: ' +
                    upi + '\n\nThank you,\n' + data.senderName + '\nNyavanandi Wines';
            }
            return;
        }
    }
}
