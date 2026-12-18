# Nyavanandi Wines

Phone-first Salesforce app for recording customer credit, payments, optional due dates, and traceable corrections in INR (₹).

## Architecture

- Salesforce Contacts hold each customer's name and phone number.
- `Khata_Customer__c` marks Contacts that belong in this app; unrelated Contacts stay out of the customer lists.
- Each `Khata_Entry__c` links straight to its customer Contact. There is no separate Khata Account to create or manage.
- Every sale, payment, opening balance, or correction is a separate `Khata_Entry__c` record. The current balance is calculated from these records; it is not saved as a separate number. Salesforce keeps who created and last changed each entry and when.
- In the transaction list, `+₹` means money added to the amount due and `−₹` means a payment or correction that reduces it. Each row also shows the pending balance immediately after that transaction. The creator and creation time are always shown; last-edited details appear only if the entry was changed after it was created.
- Balances and aging are calculated from the ledger in Apex. Payments apply to the oldest open purchase by default; staff can select another open purchase. A payment is rejected if no balance is due or if its amount exceeds the current balance, preventing new overpayments. Existing advance payments are still carried forward to future credits.
- Corrections are new Adjustment entries. Entry amount, type, dates, description, adjustment direction, and payment allocation have field history enabled in addition to Salesforce Created/Modified audit fields.
- The `khataDashboard` LWC is labeled Nyavanandi Wines and has four tabs: Find customer, Highest amount due, Open credit priority, and Internal. Find Customer shows the 10 customers with the most ledger activity by default, then filters all customers by name/phone; multiple matches show a reminder to check the phone number before selecting. Paid customers show green, overdue balances red, and balances not yet overdue or without a due date orange. The customer tabs have Refresh buttons; manual Refresh closes the selected customer and reloads the lists, while saving a sale, payment, or correction reloads the customer lists and open ledger.
- The customer tabs each have their own name/phone search. Highest amount due sorts highest balance first. Open credit priority includes the oldest open credit, with overdue credits sorted by greatest days overdue, then due soon and upcoming dates; credits without due dates are ordered by oldest open date. Filters are available for all, overdue, due soon (next 7 days), upcoming, and no due date.
- The Internal tab shows total outstanding and overdue balances, the customer with the highest Credit Sale total in the current calendar month, and the editable organization UPI ID. The UPI ID is stored in the organization-wide Nyavanandi Payment Settings record; the existing `Khata_Payment_Settings__mdt` default is used until a runtime setting is saved. Payments and opening balances do not count as monthly spending.
- The Internal tab's Generate Excel report button prepares a workbook with one row per customer, their phone number and due amount, and one column per ledger entry. Tap the resulting Download Excel report link to save it to the device. Desktop uses direct downloads; mobile devices can share when supported. This local download action does not upload a file. Android can also use a device save picker where supported. If the embedded browser blocks downloads or only offers Camera/Files, use Share or download in Chrome. The staff-only page regenerates the latest workbook at page load. Keep the browser bundle KhataExcelJs.js in sync with reportWorkbook.js (omit the module exports).
- Selecting a customer shows the summary and ledger below the tabs and hides customer suggestions. Starting a search in any customer tab closes that panel and shows matching results.
- Credit sales start with a due date 10 days from today. Staff can change or clear it.
- The selected customer's Call action opens the device dialer when a valid phone number is available.
- New customers need a name; phone number, village, and age are optional. Credit descriptions are optional. Amounts must be positive.
- Choose English or Telugu before sharing. Drafts follow the most recently posted entry: credit, payment, adjustment or opening balance. A payment or correction that clears the balance enables a text-only confirmation with no QR or UPI instructions. Overdue is a portion of the current balance. Android with UPI: Share requests balance text plus a PNG; Share QR requests the PNG alone. In the embedded Android app, use Choose app from the preview or tap Open in Chrome or copy the staff link into Chrome. Sign in to Wines if prompted and tap Share on the preview, or download the PNG. The preview checks the link timestamp (10 minutes), Salesforce access and current balance. Never send the staff URL to customers. Share on WhatsApp opens the saved number with a text draft only. Check the recipient and caption before sending. iPhone retains Share and Copy QR.
- Adding a new customer or ledger entry sends a concise Salesforce custom notification to other active users assigned the staff permission set, excluding the user who made the change. Customer alerts show the customer name; entry alerts show only the action, customer name, and amount. Tapping the notification opens the new record. The notification type supports desktop and mobile; each staff member must allow Salesforce notifications on their phone and enable the Salesforce app's push notifications.
- The Add payment action is shown only while the selected customer has a positive amount due.
- `KhataAssistantActions` is a read-only deterministic Apex action. Agentforce availability must be confirmed by an org admin before an agent is configured.

## Org setup

The workspace is a Salesforce DX project using API 68.0. `dev` is the development alias and `Wines` is the org that previously held the Khata setup. The project folder is not a Git repository; initialize Git and add a remote before team deployment.

Assign the `Nyavanandi Wines Staff` permission set to staff users in each org, and add those same users to the `Khata Staff Contacts` public group. The group's sharing rule grants edit access only to Contacts marked as Khata customers; it does not grant Contact deletion or change access to unrelated Contacts. No Salesforce users are created by this project.

## Saved reports and settled entries

Internal → Saved reports lists the latest 100 visible Excel snapshots. Save report now creates an independent copy in Salesforce Files. The owner can remove a file for everyone after downloading it. Active staff get viewer links at creation; review those links when staff leave. No automatic file deletion is configured.

Wines schedules KhataMaintenance as Khata Excel Files - 12 PM IST (Los Angeles cron: 0 30 22,23 * * ?). The noon IST guard selects one run across daylight saving changes. Keep the scheduling account active and assigned to staff. Recreate this job separately from the email job after deploying in another org.

Active Khata staff can confirm deletion through a payment at exactly zero running balance without general ledger delete permission. Only the validated prefix can be deleted by this action. Ordering is transaction date, creation time, then record ID. The server locks and rechecks the entry IDs, balance and retained payment links before ordinary Salesforce deletion. Save a snapshot first: future summaries and reports exclude deleted entries. Existing files and emails do not change.

## Staff report email

Internal → Send report now sends a fresh Excel snapshot in one email with the distinct addresses of all active staff permission-set assignees visible in To, including the sender. Each address counts against the daily Salesforce single-email recipient limit. The manual email summarizes today so far in India. The nightly summary covers the previous IST business date, using transaction dates for sales and collections and creation time for new customers. Staff totals are attributed to the user who entered each transaction. Both attach the current live ledger, including any activity after midnight. Neither path creates a Salesforce File. The attachment contains sensitive customer information.

Wines scheduled job: Khata Staff Excel Report - 1 AM IST. The Los Angeles scheduling account uses `0 30 11,12 * * ?` for standard/daylight time. Only the 19:30 UTC window enqueues delivery. Check Apex Jobs for the nightly queueable outcome. A completed job means Salesforce accepted submission, not that Gmail placed it in the inbox. Keep the scheduling user assigned to the staff permission set. Deploying metadata alone does not schedule a new org.

## Deploy to the development org

The `dev` alias did not have Khata objects when inspected. Deploy the app metadata and run its Apex tests:

```powershell
sf project deploy start --target-org dev --manifest manifest/khata-final-deploy.xml --test-level RunLocalTests
```

## Move an org with the old Khata Account model to the new model

This migration keeps Contacts and ledger entries. It copies each entry's customer link from its Khata Account to the new direct Contact lookup, then deletes only the obsolete Khata Account object and its tab.

1. Deploy the two additive fields first:

   ```powershell
   sf project deploy start --target-org Wines `
     --source-dir force-app/main/default/objects/Contact/fields/Khata_Customer__c.field-meta.xml `
     --source-dir force-app/main/default/objects/Khata_Entry__c/fields/Borrower__c.field-meta.xml
   ```

2. Run the idempotent data-link migration as an org admin:

   ```powershell
   sf apex run --target-org Wines --file scripts/migrateKhataEntriesToContacts.apex
   ```

3. Check that the migration reports the expected number of linked entries. Verify every old ledger entry has a `Borrower__c` Contact before continuing:

   ```powershell
   sf data query --target-org Wines --query "SELECT COUNT() FROM Khata_Entry__c WHERE Borrower__c = null"
   ```

   The result must be zero. Do not proceed if the Apex migration or this check fails.

4. Deploy the app and tests, removing the old relationship field before deleting the old object:

   ```powershell
   sf project deploy start --target-org Wines `
     --manifest manifest/khata-final-deploy.xml `
     --pre-destructive-changes manifest/destructiveChangesPre.xml `
     --post-destructive-changes manifest/destructiveChangesPost.xml `
     --purge-on-delete `
     --test-level RunLocalTests
   ```

5. Reassign or confirm the staff permission set, open the Nyavanandi Wines app, and verify customer history, a new sale, a payment, and manual Refresh.

This permanently removes the Khata Account records and metadata, not Contacts or `Khata_Entry__c` history. Back up the org first. Do not run the destructive deploy unless the migration verification returned zero.

## Paper-book migration

Use [data-import/khata-borrowers-opening-balances.csv](data-import/khata-borrowers-opening-balances.csv) as a staging template. Do not type uncertain amounts. Resolve any `Review Required` balance with staff before adding an entry.

1. Import Contacts using `LastName`, `MobilePhone`, and optional village/language fields. Mark imported borrowers with `Khata_Customer__c = true`. Normalize mobile numbers and review duplicate matches.
2. For each verified balance, create exactly one `Khata_Entry__c` with `Entry_Type__c = Opening Balance`, the as-of date, amount, notes that identify the paper book, and `Borrower__c` set to the Contact.
3. If a balance is unknown, do not guess or create an opening entry.
4. After launch, record each sale and payment as its own Khata Entry. Never erase a ledger entry to correct it.

## Agentforce and operations

The previous org check found no Agentforce agent definition in `Wines`; this does not prove whether the feature is licensed or enabled. An admin must confirm availability in Setup, then configure a read-only employee agent with the Apex action and test it using both staff users. No fake chatbot or external AI service is included.

Standard Developer Edition storage is limited to 5 MB. Monitor Setup → Company Information → Data Storage and export Contacts and Khata Entries regularly. This MVP adds no external database or automated WhatsApp reminders.

## Verification

- Run Apex tests during deployment with `--test-level RunLocalTests`.
- The Salesforce deployment validates Apex and LWC compilation.
- Local LWC Jest tests use `npm run test:unit` after dependencies are installed.
