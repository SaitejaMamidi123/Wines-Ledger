public with sharing class KhataAssistantActions {
    public class Request {
        @InvocableVariable(required=true) public String questionType;
        @InvocableVariable public Id borrowerContactId;
        @InvocableVariable public Date startDate;
        @InvocableVariable public Date endDate;
    }

    public class Response {
        @InvocableVariable public String answer;
        @InvocableVariable public String dataJson;
    }

    @InvocableMethod(
        label='Khata Read-only Summary'
        description='Deterministic read-only khata lookup for Agentforce topics. Never creates, edits, or deletes records.'
    )
    public static List<Response> summarize(List<Request> requests) {
        List<Response> output = new List<Response>();
        for (Request request : requests) {
            Date startDate = request.startDate == null
                ? Date.today().toStartOfMonth()
                : request.startDate;
            Date endDate = request.endDate == null ? Date.today() : request.endDate;
            List<Khata_Entry__c> entries;
            if (request.borrowerContactId == null) {
                entries = [
                    SELECT Entry_Type__c, Amount__c, Transaction_Date__c, Due_Date__c,
                        Description__c, Notes__c, Adjustment_Direction__c, Borrower__r.Name
                    FROM Khata_Entry__c
                    WITH USER_MODE
                    ORDER BY Transaction_Date__c ASC
                ];
            } else {
                entries = [
                    SELECT Entry_Type__c, Amount__c, Transaction_Date__c, Due_Date__c,
                        Description__c, Notes__c, Adjustment_Direction__c, Borrower__r.Name
                    FROM Khata_Entry__c
                    WHERE Borrower__c = :request.borrowerContactId
                    WITH USER_MODE
                    ORDER BY Transaction_Date__c ASC
                ];
            }

            Decimal total = 0;
            Decimal collected = 0;
            Decimal overdue = 0;
            Date lastPayment;
            Map<String, Decimal> byBorrower = new Map<String, Decimal>();
            List<Map<String, Object>> ledger = new List<Map<String, Object>>();
            for (Khata_Entry__c entry : entries) {
                Decimal signed = (
                    entry.Entry_Type__c == 'Payment' ||
                    (entry.Entry_Type__c == 'Adjustment' && entry.Adjustment_Direction__c == 'Decrease')
                ) ? -entry.Amount__c : entry.Amount__c;
                total += signed;
                String borrower = entry.Borrower__r.Name;
                byBorrower.put(
                    borrower,
                    (byBorrower.containsKey(borrower) ? byBorrower.get(borrower) : 0) + signed
                );
                if (
                    entry.Entry_Type__c == 'Payment' &&
                    entry.Transaction_Date__c >= startDate &&
                    entry.Transaction_Date__c <= endDate
                ) {
                    collected += entry.Amount__c;
                }
                if (
                    entry.Entry_Type__c == 'Payment' &&
                    (lastPayment == null || entry.Transaction_Date__c > lastPayment)
                ) {
                    lastPayment = entry.Transaction_Date__c;
                }
                if (
                    entry.Entry_Type__c == 'Credit Sale' &&
                    entry.Due_Date__c != null &&
                    entry.Due_Date__c < Date.today()
                ) {
                    overdue += entry.Amount__c;
                }
                ledger.add(new Map<String, Object>{
                    'borrower' => borrower,
                    'type' => entry.Entry_Type__c,
                    'amount' => entry.Amount__c,
                    'date' => entry.Transaction_Date__c,
                    'dueDate' => entry.Due_Date__c,
                    'description' => entry.Description__c,
                    'notes' => entry.Notes__c
                });
            }

            Response response = new Response();
            String type = String.isBlank(request.questionType)
                ? 'summary'
                : request.questionType.toLowerCase();
            if (type.contains('last payment')) {
                response.answer = 'Last payment date: ' + String.valueOf(lastPayment) + '.';
            } else if (type.contains('collect')) {
                response.answer =
                    'Collections from ' + String.valueOf(startDate) + ' through ' +
                    String.valueOf(endDate) + ': INR ' + String.valueOf(collected.setScale(2)) + '.';
            } else if (type.contains('overdue')) {
                response.answer =
                    'Overdue credit-sale amount based only on entered due dates: INR ' +
                    String.valueOf(overdue.setScale(2)) + '.';
            } else {
                response.answer = 'Current outstanding balance: INR ' + String.valueOf(total.setScale(2)) + '.';
            }
            response.dataJson = type.contains('ledger')
                ? JSON.serialize(ledger)
                : JSON.serialize(byBorrower);
            output.add(response);
        }
        return output;
    }
}
