public without sharing class KhataReportEmail implements Schedulable {
    private static final String INDIA = 'Asia/Kolkata';
    private static final String SHEET = '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">';

    // Wines schedules at 11:30 and 12:30 Pacific. Only one is 19:30 UTC
    // (01:00 IST) on any given date, even across daylight-saving changes.
    public void execute(SchedulableContext context) {
        if (isDeliveryHour(System.now())) sendReport();
    }

    @TestVisible
    private static Boolean isDeliveryHour(Datetime instant) {
        // Allow up to an hour for Salesforce to start the scheduled job.
        return instant.addMinutes(-30).hourGmt() == 19;
    }

    public static Integer sendReport() {
        Set<Id> staff = new Set<Id>();
        for (PermissionSetAssignment assignment : [
            SELECT AssigneeId FROM PermissionSetAssignment
            WHERE PermissionSet.Name = 'Village_Shop_Khata_Staff'
            AND Assignee.IsActive = true AND IsActive = true
        ]) staff.add(assignment.AssigneeId);
        if (!staff.contains(UserInfo.getUserId())) {
            throw new AuraHandledException('Only active Khata staff can email the report.');
        }
        Datetime stamp = System.now();
        String day = stamp.format('yyyy-MM-dd', INDIA);
        String exported = stamp.format('yyyy-MM-dd HH:mm', INDIA) + ' IST';
        List<KhataController.ReportCustomer> customers = KhataController.getCustomerReport();
        Messaging.EmailFileAttachment attachment = new Messaging.EmailFileAttachment();
        attachment.setFileName('Nyavanandi-Wines-Customer-Report-' + day + '.xlsx');
        attachment.setContentType('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        attachment.setBody(workbook(customers, exported));
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        for (Id recipient : staff) {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setTargetObjectId(recipient);
            mail.setSaveAsActivity(false);
            mail.setSubject('Nyavanandi Wines | Customer report | ' + exported);
            mail.setPlainTextBody('Attached is the full customer ledger as of ' + exported +
                ' (' + customers.size() + ' customers). For internal staff use only.');
            mail.setFileAttachments(new List<Messaging.EmailFileAttachment>{ attachment });
            messages.add(mail);
        }
        for (Messaging.SendEmailResult result : Messaging.sendEmail(messages, true)) {
            if (!result.isSuccess()) throw new AuraHandledException('Salesforce could not send the report.');
        }
        return messages.size();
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
