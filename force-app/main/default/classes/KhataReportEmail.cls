public without sharing class KhataReportEmail implements Schedulable {
    private static final String INDIA = 'Asia/Kolkata';
    private static final String SHEET = '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">';

    // Wines schedules at 11:30 and 12:30 Pacific. Only one is 19:30 UTC
    // (01:00 IST) on any given date, even across daylight-saving changes.
    public void execute(SchedulableContext context) {
        queueIfDue(System.now());
    }

    // Queueable gives each nightly submission its own Apex Jobs success/failure record.
    @TestVisible
    private static Id queueIfDue(Datetime instant) {
        if (!isDeliveryHour(instant)) return null;
        return System.enqueueJob(new ScheduledDelivery());
    }

    public class ScheduledDelivery implements Queueable {
        public void execute(QueueableContext context) {
            KhataReportEmail.sendReport(true);
        }
    }

    @TestVisible
    private static Boolean isDeliveryHour(Datetime instant) {
        // Allow up to an hour for Salesforce to start the scheduled job.
        return instant.addMinutes(-30).hourGmt() == 19;
    }

    public static Integer sendReport() {
        return sendReport(false);
    }

    @TestVisible
    private static Date businessDate(Datetime stamp, Boolean nightly) {
        Date today = Date.valueOf(stamp.format('yyyy-MM-dd', INDIA));
        return nightly ? today.addDays(-1) : today;
    }

    private static Integer sendReport(Boolean nightly) {
        Set<Id> staff = new Set<Id>();
        Set<String> addresses = new Set<String>();
        for (PermissionSetAssignment assignment : [
            SELECT AssigneeId, Assignee.Email FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'Village_Shop_Khata_Staff'
            AND Assignee.IsActive = true AND IsActive = true
        ]) {
            staff.add(assignment.AssigneeId);
            if (String.isNotBlank(assignment.Assignee.Email)) {
                addresses.add(assignment.Assignee.Email.trim().toLowerCase());
            }
        }
        if (!staff.contains(UserInfo.getUserId())) {
            throw new AuraHandledException('Only active Khata staff can email the report.');
        }
        List<String> recipients = new List<String>(addresses);
        recipients.sort();
        if (recipients.isEmpty()) throw new ReportException('No active staff email addresses.');
        Datetime stamp = System.now();
        String day = stamp.format('yyyy-MM-dd', INDIA);
        String exported = stamp.format('yyyy-MM-dd HH:mm', INDIA) + ' IST';
        List<KhataController.ReportCustomer> customers = KhataController.getCustomerReport();
        Date reportDay = businessDate(stamp, nightly);
        DailySummary summary = new DailySummary(reportDay, stamp, nightly);
        Messaging.EmailFileAttachment attachment = new Messaging.EmailFileAttachment();
        attachment.setFileName('Nyavanandi-Wines-Customer-Report-' + day + '.xlsx');
        attachment.setContentType('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        attachment.setBody(workbook(customers, exported));
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(recipients);
        mail.setSaveAsActivity(false);
        mail.setSubject('Nyavanandi Wines | Daily credit and collections | ' + String.valueOf(reportDay));
        mail.setUseSignature(false);
        mail.setPlainTextBody(summary.plain);
        mail.setHtmlBody(summary.html);
        mail.setFileAttachments(new List<Messaging.EmailFileAttachment>{ attachment });
        Messaging.SendEmailResult result = Messaging.sendEmail(
            new List<Messaging.SingleEmailMessage>{ mail }, false
        )[0];
        if (!result.isSuccess()) {
            Messaging.SendEmailError failure = result.getErrors()[0];
            throw new ReportException('Report submission failed: ' + failure.getStatusCode() +
                ' - ' + failure.getMessage());
        }
        return recipients.size();
    }

    private class ReportException extends Exception {}


    private static String rupees(Decimal value) {
        return '₹' + String.valueOf(value.setScale(2));
    }

    private class StaffTotals {
        Decimal sales = 0;
        Decimal payments = 0;
    }

    @TestVisible
    private class DailySummary {
        public String plain = '';
        public String html = '';
        private List<Decimal> highest = new List<Decimal>();
        private List<String> names = new List<String>();

        private void section(String title) {
            plain += '\n' + title + '\n';
            html += '<tr><th colspan="2" style="text-align:left;padding:12px;background:#533042;color:white">' +
                title.escapeHtml4() + '</th></tr>';
        }

        private void item(String label, String value, String color) {
            plain += label + ': ' + value + '\n';
            html += '<tr><td style="padding:9px;border-bottom:1px solid #eadfd7">' + label.escapeHtml4() +
                '</td><td style="padding:9px;border-bottom:1px solid #eadfd7;text-align:right;color:' +
                color + '"><strong>' + value.escapeHtml4() + '</strong></td></tr>';
        }

        private void rank(String customer, Decimal balance) {
            Integer i = 0;
            while (i < highest.size() && highest[i] >= balance) i++;
            if (i >= 10) return;
            if (i == highest.size()) {
                highest.add(balance);
                names.add(customer);
            } else {
                highest.add(i, balance);
                names.add(i, customer);
            }
            if (highest.size() > 10) {
                highest.remove(10);
                names.remove(10);
            }
        }

        public DailySummary(Date day, Datetime stamp, Boolean nightly) {
            String exported = stamp.format('yyyy-MM-dd HH:mm', INDIA) + ' IST';
            Datetime cutoff = nightly ? Datetime.newInstanceGmt(day.addDays(1), Time.newInstance(0,0,0,0)).addMinutes(-330) : stamp.addSeconds(1);
            Datetime startOfDay = Datetime.newInstanceGmt(day, Time.newInstance(0,0,0,0)).addMinutes(-330);
            Map<Id, Contact> contacts = new Map<Id, Contact>([
                SELECT Id, Name, CreatedDate FROM Contact
                WHERE Khata_Customer__c = true AND CreatedDate < :cutoff WITH USER_MODE ORDER BY Name
            ]);
            Integer added = 0;
            for (Contact person : contacts.values()) if (person.CreatedDate >= startOfDay) added++;
            Set<Id> ids = contacts.keySet();
            Map<Id,List<Khata_Entry__c>> ledger = new Map<Id,List<Khata_Entry__c>>();
            Map<Id,StaffTotals> byStaff = new Map<Id,StaffTotals>();
            Map<Id,String> staffNames = new Map<Id,String>();
            Decimal credit = 0, payments = 0, other = 0, opening = 0, closing = 0;
            Decimal week = 0, month = 0, older = 0;
            Integer pending = 0;
            for (Khata_Entry__c e : [
                SELECT Id, Borrower__c, Entry_Type__c, Amount__c, Due_Date__c, Transaction_Date__c,
                    Adjustment_Direction__c, Applied_To_Entry__c, CreatedById, CreatedBy.Name
                FROM Khata_Entry__c WHERE Borrower__c IN :ids AND Transaction_Date__c <= :day
                WITH USER_MODE ORDER BY Transaction_Date__c, CreatedDate, Id
            ]) {
                if (!ledger.containsKey(e.Borrower__c)) ledger.put(e.Borrower__c, new List<Khata_Entry__c>());
                ledger.get(e.Borrower__c).add(e);
                if (e.Transaction_Date__c != day) continue;
                if (e.Entry_Type__c != 'Credit Sale' && e.Entry_Type__c != 'Payment') {
                    other += KhataController.signedAmount(e);
                    continue;
                }
                if (!byStaff.containsKey(e.CreatedById)) {
                    byStaff.put(e.CreatedById, new StaffTotals());
                    staffNames.put(e.CreatedById, e.CreatedBy.Name);
                }
                if (e.Entry_Type__c == 'Payment') {
                    payments += e.Amount__c;
                    byStaff.get(e.CreatedById).payments += e.Amount__c;
                } else {
                    credit += e.Amount__c;
                    byStaff.get(e.CreatedById).sales += e.Amount__c;
                }
            }
            for (Id customer : ledger.keySet()) {
                List<Khata_Entry__c> entries = ledger.get(customer);
                Map<Id,Decimal> unpaid = KhataController.calculateRemainingByEntry(entries);
                Decimal prior = 0, balance = 0;
                for (Khata_Entry__c e : entries) {
                    balance += KhataController.signedAmount(e);
                    if (e.Transaction_Date__c < day) prior = balance;
                    if (!unpaid.containsKey(e.Id) || e.Due_Date__c == null || e.Due_Date__c >= day) continue;
                    Integer days = e.Due_Date__c.daysBetween(day);
                    if (days <= 7) week += unpaid.get(e.Id);
                    else if (days <= 30) month += unpaid.get(e.Id);
                    else older += unpaid.get(e.Id);
                }
                if (prior > 0) opening += prior;
                if (balance <= 0) continue;
                pending++;
                closing += balance;
                rank(contacts.get(customer).Name, balance);
            }
            String title = 'Daily credit and collections | ' + String.valueOf(day) + (nightly ? ' · Day close' : ' · So far');
            String intro = 'Dear team, here is the ledger summary for ' + String.valueOf(day) + ' (IST).';
            plain = 'Nyavanandi Wines | ' + title + '\n' + intro + '\n';
            html = '<div style="max-width:620px;margin:auto;font:15px/1.5 Arial,sans-serif;color:#302531">' +
                '<h2 style="color:#633044">Nyavanandi Wines</h2><strong>' + title + '</strong><p>' + intro +
                '</p><table style="width:100%;border-collapse:collapse;font:14px Arial,sans-serif">';
            String ink = '#332735', green = '#146044', red = '#a32c26';
            section('Business summary');
            item('Total customers', String.valueOf(contacts.size()), ink);
            item('New customers', String.valueOf(added), ink);
            item('Customers with dues', String.valueOf(pending), ink);
            item('Previous outstanding', rupees(opening), ink);
            item('Credit sales', rupees(credit), ink);
            item('Collections', rupees(payments), green);
            if (other != 0) item('Opening entries and adjustments (net)', rupees(other), ink);
            item(nightly ? 'Closing outstanding' : 'Current outstanding', rupees(closing), ink);
            item('Overdue within outstanding', rupees(week + month + older), red);
            section('Overdue balances');
            item('1–7 days', rupees(week), ink);
            item('8–30 days', rupees(month), ink);
            item('Over 30 days', rupees(older), red);
            section('Top 10 outstanding balances');
            if (names.isEmpty()) item('No outstanding balances', rupees(0), green);
            for (Integer i = 0; i < names.size(); i++) item(String.valueOf(i+1) + '. ' + names[i], rupees(highest[i]), ink);
            section('Recorded by staff · Credit / Collections');
            if (byStaff.isEmpty()) item('No credit sales or payments', '—', ink);
            for (Id creator : byStaff.keySet()) {
                StaffTotals totals = byStaff.get(creator);
                item(staffNames.get(creator), rupees(totals.sales) + ' / ' + rupees(totals.payments), green);
            }
            String note = 'The attached Excel ledger is current as of ' + exported +
                (nightly ? ' and may include activity after midnight.' : '.') +
                ' Please check recent payments before following up on overdue balances.';
            plain += '\n' + note + '\n\nNyavanandi Wines\nConfidential · Internal staff only';
            html += '</table><p>' + note + '</p><strong>Nyavanandi Wines</strong><br/><small>Confidential · Internal staff only</small></div>';
        }
    }

    private static String cell(String value, Integer style) {
        String safe = value == null ? '' : value.replaceAll('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]', '').escapeXml();
        return '<c t="inlineStr" s="' + style + '"><is><t>' + safe + '</t></is></c>';
    }

    private static String amountCell(Decimal amount) {
        return '<c s="' + (amount > 0 ? 5 : 6) + '"><v>' + amount.setScale(2) + '</v></c>';
    }

    private static String entryCell(KhataController.ReportEntry e) {
        Boolean adjustment = e.entryType == 'Adjustment';
        Boolean reduced = e.entryType == 'Payment' || (adjustment && e.adjustmentDirection == 'Decrease');
        String detail = String.valueOf(e.transactionDate) + ' | ' + e.entryType +
            (adjustment ? ' (' + e.adjustmentDirection + ')' : '') + ' | ₹' + e.amount.setScale(2);
        if (String.isNotBlank(e.description)) detail += ' | Details: ' + e.description;
        if (e.dueDate != null) detail += ' | Due: ' + e.dueDate;
        if (String.isNotBlank(e.notes)) detail += ' | Notes: ' + e.notes;
        if (String.isNotBlank(e.adjustmentReason)) detail += ' | Reason: ' + e.adjustmentReason;
        return cell(detail, reduced ? 3 : 2);
    }

    @TestVisible
    private static Blob workbook(List<KhataController.ReportCustomer> customers, String exported) {
        Decimal total = 0;
        Integer longest = 0;
        List<String> rows = new List<String>();
        for (KhataController.ReportCustomer customer : customers) {
            total += customer.dueAmount;
            longest = Math.max(longest, customer.entries.size());
            List<String> cells = new List<String>{
                cell(customer.name, 0), cell(customer.mobile, 0), amountCell(customer.dueAmount)
            };
            for (KhataController.ReportEntry entry : customer.entries) cells.add(entryCell(entry));
            rows.add('<row>' + String.join(cells, '') + '</row>');
        }
        List<String> headers = new List<String>{cell('Customer Name', 1), cell('Phone Number', 1), cell('Due Amount (₹)', 1)};
        for (Integer n = 1; n <= longest; n++) headers.add(cell('Entry ' + n, 1));
        Compression.ZipWriter zip = new Compression.ZipWriter();
        addTemplate(zip);
        zip.addEntry('xl/worksheets/sheet1.xml', Blob.valueOf(SHEET +
            '<cols><col min="1" max="2" width="32" customWidth="1"/></cols><sheetData>' +
            '<row>' + cell('Nyavanandi Wines', 1) + cell('Customer report', 1) + '</row>' +
            '<row>' + cell('Exported', 0) + cell(exported, 0) + '</row>' +
            '<row>' + cell('Customers', 0) + '<c><v>' + customers.size() + '</v></c></row>' +
            '<row>' + cell('Total due', 0) + amountCell(total) + '</row></sheetData></worksheet>'));
        zip.addEntry('xl/worksheets/sheet2.xml', Blob.valueOf(SHEET +
            '<sheetViews><sheetView workbookViewId="0"><pane xSplit="3" ySplit="1" topLeftCell="D2" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>' +
            '<sheetFormatPr defaultRowHeight="45"/><cols><col min="1" max="3" width="24" customWidth="1"/>' +
            '<col min="4" max="16384" width="52" customWidth="1"/></cols><sheetData><row>' +
            String.join(headers, '') + '</row>' + String.join(rows, '') + '</sheetData></worksheet>'));
        return zip.getArchive();
    }

    // Static Open XML parts shared in structure with the dashboard workbook.
    private static void addTemplate(Compression.ZipWriter zip) {
        zip.addEntry('[Content_Types].xml', Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
            '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
            '<Default Extension="xml" ContentType="application/xml"/>' +
            '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
            '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
            '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
            '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>' +
            '</Types>'
        ));
        zip.addEntry('_rels/.rels', Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
            '</Relationships>'
        ));
        zip.addEntry('xl/workbook.xml', Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
            '<sheets><sheet name="Summary" sheetId="1" r:id="rId1"/><sheet name="Customer Report" sheetId="2" r:id="rId2"/></sheets>' +
            '</workbook>'
        ));
        zip.addEntry('xl/_rels/workbook.xml.rels', Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>' +
            '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' +
            '</Relationships>'
        ));
        zip.addEntry('xl/styles.xml', Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
            '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">' +
            '<numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;₹&quot;#,##0.00"/></numFmts>' +
            '<fonts count="4">' +
            '<font><sz val="11"/><name val="Calibri"/></font>' +
            '<font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font>' +
            '<font><b/><color rgb="FFC00000"/><sz val="10"/><name val="Calibri"/></font>' +
            '<font><b/><color rgb="FF008000"/><sz val="10"/><name val="Calibri"/></font>' +
            '</fonts>' +
            '<fills count="3">' +
            '<fill><patternFill patternType="none"/></fill>' +
            '<fill><patternFill patternType="gray125"/></fill>' +
            '<fill><patternFill patternType="solid"><fgColor rgb="FF54202B"/><bgColor indexed="64"/></patternFill></fill>' +
            '</fills>' +
            '<borders count="2">' +
            '<border><left/><right/><top/><bottom/><diagonal/></border>' +
            '<border><left/><right/><top/><bottom style="thin"><color rgb="FFD7BD7A"/></bottom><diagonal/></border>' +
            '</borders>' +
            '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>' +
            '<cellXfs count="7">' +
            '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' +
            '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"><alignment vertical="center" wrapText="1"/></xf>' +
            '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="top" wrapText="1"/></xf>' +
            '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="top" wrapText="1"/></xf>' +
            '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' +
            '<xf numFmtId="164" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>' +
            '<xf numFmtId="164" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>' +
            '</cellXfs>' +
            '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>' +
            '<dxfs count="0"/>' +
            '<tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>' +
            '</styleSheet>'
        ));
    }
}
