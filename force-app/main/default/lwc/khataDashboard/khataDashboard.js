import LightningConfirm from 'lightning/confirm';
import mayDeleteEntries from '@salesforce/apex/KhataMaintenance.mayDeleteEntries';
import deleteSettled from '@salesforce/apex/KhataMaintenance.deleteSettled';
import saveNow from '@salesforce/apex/KhataMaintenance.saveNow';
import savedReports from '@salesforce/apex/KhataMaintenance.savedReports';
import deleteReport from '@salesforce/apex/KhataMaintenance.deleteReport';
import qrcode from './qrEncoder';
import { LightningElement, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getDashboard from '@salesforce/apex/KhataController.getDashboard';
import findContacts from '@salesforce/apex/KhataController.findContacts';
import getOpenPurchases from '@salesforce/apex/KhataController.getOpenPurchases';
import getLedger from '@salesforce/apex/KhataController.getLedger';
import createEntry from '@salesforce/apex/KhataController.createEntry';
import saveBorrowerRecord from '@salesforce/apex/KhataController.saveBorrower';
import getContactDetails from '@salesforce/apex/KhataController.getContactDetails';
import saveContactDetails from '@salesforce/apex/KhataController.saveContactDetails';
import saveUpiIdSetting from '@salesforce/apex/KhataController.saveUpiId';
import getCustomerReport from '@salesforce/apex/KhataController.getCustomerReport';
import sendReportNow from '@salesforce/apex/KhataController.sendReportNow';
import { createCustomerReportXlsx } from './reportWorkbook';

const blankData = {
  outstanding: 0,
  overdue: 0,
  noDue: 0,
  age1To7: 0,
  age8To30: 0,
  ageOver30: 0,
  collections: 0,
  customerOfMonthName: null,
  customerOfMonthAmount: 0,
  borrowers: [],
  activity: []
};

export default class KhataDashboard extends NavigationMixin(LightningElement) {
  @track data = blankData;
  @track matches = [];
  @track ledger = [];
  @track openPurchases = [];

  selectedPaymentPurchaseId = '';
  searchTerm = '';
  customerSort = 'amountDesc';
  dueSearchTerm = '';
  dueFilter = 'all';
  loading = false;
  errorMessage = '';
  showBorrower = false;
  showContactEditor = false;
  showEntry = false;
  contactDraft = {};
  selectedContactId;
  selectedContactName = '';
  selectedBorrower;
  activeTab;
  dueDateValue = '';
  paymentAmount = '';
  upiIdDraft = '';
  successMessage = '';
  entryType;
  reportDownloadUrl;
  reportDownloadFileName = '';
  reportBlob;
  get isAndroid() {
    return /Android/i.test(navigator.userAgent);
  }

  get salesforceOrigin() {
    return window.location.origin.replace(/\.lightning\.force\.com$/, '.my.salesforce.com');
  }

  get reportDashboardUrl() {
    return this.salesforceOrigin + '/apex/KhataExcel';
  }

  selectReportLink(event) {
    event.target.select();
  }

  savingEntry = false;

  adjustmentOptions = [
    { label: 'Increase balance', value: 'Increase' },
    { label: 'Decrease balance', value: 'Decrease' }
  ];

  contactLanguageOptions = [
    { label: 'Select a language', value: '' },
    { label: 'Hindi', value: 'Hindi' },
    { label: 'English', value: 'English' },
    { label: 'Other', value: 'Other' }
  ];

  dueFilterOptions = [
    { label: 'All open credits', value: 'all' },
    { label: 'High amount due', value: 'highAmount' },
    { label: 'Overdue', value: 'overdue' },
    { label: 'Due soon (next 7 days)', value: 'dueSoon' },
    { label: 'Upcoming', value: 'upcoming' },
    { label: 'No due date', value: 'noDueDate' }
  ];

  customerSortOptions = [
    { label: 'Due amount: highest first', value: 'amountDesc' },
    { label: 'Due amount: lowest first', value: 'amountAsc' },
    { label: 'Name: A to Z', value: 'nameAsc' },
    { label: 'Name: Z to A', value: 'nameDesc' }
  ];

  connectedCallback() {
    mayDeleteEntries().then(allowed => { this.allowCleanup = allowed; }).catch(() => { this.allowCleanup = false; });
    this.refresh();
  }

  disconnectedCallback() {
    if (this.reportDownloadUrl) {
      URL.revokeObjectURL(this.reportDownloadUrl);
      this.reportDownloadUrl = null;
    }
    this.reportBlob = null;
  }

  get hasSearchTerm() {
    return Boolean(this.searchTerm.trim());
  }

  get searchResults() {
    const customers = [...this.data.borrowers]
      .filter((customer) => this.matchesCustomer(customer, this.searchTerm))
      .sort(
        (left, right) =>
          right.activityCount - left.activityCount || right.balance - left.balance
      );
    return (this.hasSearchTerm ? customers : customers.slice(0, 10)).map((customer) =>
      this.withStatus(customer)
    );
  }

  get showNoResults() {
    return this.hasSearchTerm && !this.loading && this.searchResults.length === 0;
  }

  get showNoCustomers() {
    return !this.hasSearchTerm && !this.loading && this.searchResults.length === 0;
  }

  get showSimilarNameWarning() {
    return this.hasSearchTerm && this.searchResults.length > 1;
  }

  get dueCustomers() {
    const now = new Date();
    const today = this.toDateKey(now);
    now.setDate(now.getDate() + 7);
    const dueSoonThrough = this.toDateKey(now);
    const daysUntil = (dateKey) =>
      Math.round(
        (Date.parse(`${dateKey}T00:00:00Z`) - Date.parse(`${today}T00:00:00Z`)) /
          86400000
      );
    const categoryFor = (customer) => {
      if (customer.overdue > 0) return 'overdue';
      if (!customer.earliestDueDate) return 'noDueDate';
      return customer.earliestDueDate <= dueSoonThrough ? 'dueSoon' : 'upcoming';
    };
    const categoryRank = {
      overdue: 0,
      dueSoon: 1,
      upcoming: 2,
      noDueDate: 3
    };
    return [...this.data.borrowers]
      .filter((customer) => {
        if (
          customer.balance <= 0 ||
          !customer.oldestCreditDate ||
          customer.oldestCreditBalance <= 0 ||
          !this.matchesCustomer(customer, this.dueSearchTerm)
        ) {
          return false;
        }
        if (this.dueFilter === 'all') return true;
        if (this.dueFilter === 'highAmount') return customer.highBalance;
        return categoryFor(customer) === this.dueFilter;
      })
      .sort((left, right) => {
        if (this.dueFilter === 'highAmount') {
          return right.balance - left.balance;
        }
        const leftCategory = categoryFor(left);
        const rightCategory = categoryFor(right);
        if (categoryRank[leftCategory] !== categoryRank[rightCategory]) {
          return categoryRank[leftCategory] - categoryRank[rightCategory];
        }
        if (leftCategory === 'overdue') {
          return (
            right.overdueDays - left.overdueDays ||
            left.oldestCreditDate.localeCompare(right.oldestCreditDate)
          );
        }
        if (leftCategory === 'noDueDate') {
          return left.oldestCreditDate.localeCompare(right.oldestCreditDate);
        }
        return (
          left.earliestDueDate.localeCompare(right.earliestDueDate) ||
          left.oldestCreditDate.localeCompare(right.oldestCreditDate)
        );
      })
      .map((customer) => {
        const category = categoryFor(customer);
        const remainingDays = customer.earliestDueDate
          ? daysUntil(customer.earliestDueDate)
          : null;
        const priorityLabel = {
          overdue: `${customer.overdueDays} ${customer.overdueDays === 1 ? 'day' : 'days'} overdue`,
          dueSoon:
            remainingDays === 0
              ? 'Due today'
              : remainingDays === 1
                ? 'Due tomorrow'
                : `Due in ${remainingDays} days`,
          upcoming: `Due in ${remainingDays} days`,
          noDueDate: 'No due date'
        }[category];
        const priorityClass = {
          overdue: 'priority-badge priority-overdue',
          dueSoon: 'priority-badge priority-soon',
          upcoming: 'priority-badge priority-upcoming',
          noDueDate: 'priority-badge priority-no-date'
        }[category];
        const dueDateClass = {
          overdue: 'priority-due-date due-date-overdue',
          dueSoon: 'priority-due-date due-date-soon',
          upcoming: 'priority-due-date due-date-upcoming',
          noDueDate: 'priority-due-date'
        }[category];
        const dueDateLabel =
          category === 'overdue'
            ? `Overdue since ${customer.earliestDueDate}`
            : `Due on ${customer.earliestDueDate}`;
        return {
          ...this.withStatus(customer),
          priorityLabel,
          priorityClass,
          dueDateClass,
          dueDateLabel
        };
      });
  }

  get allCustomers() {
    const customers = this.data.borrowers.map((customer) => ({
      ...customer,
      dueAmount: Math.max(0, Number(customer.balance) || 0)
    }));
    const compareName = (left, right) =>
      left.name.localeCompare(right.name, undefined, { sensitivity: 'base' });
    const compareAmount = (left, right) => left.dueAmount - right.dueAmount;

    return customers.sort((left, right) => {
      if (this.customerSort === 'nameAsc') return compareName(left, right);
      if (this.customerSort === 'nameDesc') return compareName(right, left);
      if (this.customerSort === 'amountAsc') {
        return compareAmount(left, right) || compareName(left, right);
      }
      return compareAmount(right, left) || compareName(left, right);
    });
  }

  toDateKey(date) {
    return [
      date.getFullYear(),
      String(date.getMonth() + 1).padStart(2, '0'),
      String(date.getDate()).padStart(2, '0')
    ].join('-');
  }

  matchesCustomer(customer, searchTerm) {
    const query = searchTerm.trim().toLowerCase();
    if (!query) return true;
    const digits = query.replace(/\D/g, '');
    const nameMatches = customer.name?.toLowerCase().includes(query);
    const mobile = customer.mobile || '';
    const mobileMatches =
      mobile.toLowerCase().includes(query) ||
      (digits.length > 0 && mobile.replace(/\D/g, '').includes(digits));
    return nameMatches || mobileMatches;
  }

  get selectedStatus() {
    return this.selectedBorrower ? this.withStatus(this.selectedBorrower) : null;
  }

  withStatus(customer) {
    if (customer.balance <= 0) {
      return {
        ...customer,
        statusLabel: 'Paid',
        statusClass: 'status-badge status-paid',
        cardClass: 'customer-card customer-paid'
      };
    }
    if (customer.overdue > 0) {
      return {
        ...customer,
        statusLabel: 'Overdue',
        statusClass: 'status-badge status-overdue',
        cardClass: 'customer-card customer-overdue'
      };
    }
    return {
      ...customer,
      statusLabel: customer.earliestDueDate ? 'Not overdue' : 'No due date',
      statusClass: 'status-badge status-pending',
      cardClass: 'customer-card customer-pending'
    };
  }

  get chronologicalLedger() {
    return [...this.ledger]
      .sort((left, right) => {
        const dateOrder = left.Transaction_Date__c.localeCompare(right.Transaction_Date__c);
        return dateOrder || new Date(left.CreatedDate) - new Date(right.CreatedDate) ||
            (left.Id < right.Id ? -1 : left.Id > right.Id ? 1 : 0);
      });
  }

  get transactionRows() {
    const currency = new Intl.NumberFormat('en-IN', {
      style: 'currency',
      currency: 'INR',
      minimumFractionDigits: 2
    });
    const dateTime = new Intl.DateTimeFormat('en-IN', {
      dateStyle: 'medium',
      timeStyle: 'short'
    });
    const dateOnly = new Intl.DateTimeFormat('en-IN', { dateStyle: 'medium' });
    const balanceAfterByEntry = new Map();
    let runningBalance = 0;
    this.chronologicalLedger.forEach((entry) => {
        const decreasesBalance =
          entry.Entry_Type__c === 'Payment' ||
          (entry.Entry_Type__c === 'Adjustment' &&
            entry.Adjustment_Direction__c === 'Decrease');
        const amount = Number(entry.Amount__c);
        runningBalance += (decreasesBalance ? -1 : 1) * Math.round(amount * 100);
        balanceAfterByEntry.set(entry.Id, runningBalance / 100);
      });

    return this.ledger.map((entry) => {
      let displayType = entry.Entry_Type__c;
      let balanceEffect = 'Adds to amount due';
      let balanceSign = '+';
      let amountClass = 'transaction-amount transaction-credit';
      let typeClass = 'transaction-type transaction-type-credit';
      if (displayType === 'Credit Sale') displayType = 'Credit';
      if (displayType === 'Opening Balance') displayType = 'Starting balance';
      if (displayType === 'Adjustment') displayType = 'Correction';
      if (entry.Entry_Type__c === 'Payment') {
        balanceEffect = 'Payment received · reduces amount due';
        balanceSign = '−';
        amountClass = 'transaction-amount transaction-payment';
        typeClass = 'transaction-type transaction-type-payment';
      } else if (entry.Entry_Type__c === 'Adjustment' && entry.Adjustment_Direction__c === 'Decrease') {
        balanceEffect = 'Correction · reduces amount due';
        balanceSign = '−';
        amountClass = 'transaction-amount transaction-payment';
        typeClass = 'transaction-type transaction-type-payment';
      } else if (entry.Entry_Type__c === 'Adjustment') {
        balanceEffect = 'Correction · adds to amount due';
        typeClass = 'transaction-type transaction-type-correction';
      }
      const createdTime = new Date(entry.CreatedDate).getTime();
      const modifiedTime = new Date(entry.LastModifiedDate).getTime();
      const changedAfterCreation =
        modifiedTime - createdTime > 1000 ||
        entry.LastModifiedBy?.Name !== entry.CreatedBy?.Name;
      return {
        ...entry,
        displayType,
        balanceEffect,
        signedAmount: `${balanceSign}${currency.format(entry.Amount__c)}`,
        amountClass,
        typeClass,
        canClean: this.allowCleanup && entry.Entry_Type__c === 'Payment' && balanceAfterByEntry.get(entry.Id) === 0,
        balanceAfterTransaction: balanceAfterByEntry.get(entry.Id),
        transactionDateDisplay: dateOnly.format(new Date(`${entry.Transaction_Date__c}T12:00:00`)),
        createdDateDisplay: dateTime.format(new Date(entry.CreatedDate)),
        modifiedDateDisplay: dateTime.format(new Date(entry.LastModifiedDate)),
        changedAfterCreation
      };
    });
  }

  get isNewContact() {
    return !this.selectedContactId;
  }

  get isPayment() {
    return this.entryType === 'Payment';
  }

  get isCreditSale() {
    return this.entryType === 'Credit Sale';
  }

  get isAdjustment() {
    return this.entryType === 'Adjustment';
  }

  get hasPositiveBalance() {
    return this.selectedBorrower?.balance > 0;
  }

  get entryTitle() {
    if (this.isPayment) return 'Add payment';
    if (this.isAdjustment) return 'Correct balance';
    return 'Add credit';
  }

  get saveEntryLabel() {
    return this.savingEntry ? 'Saving...' : 'Save';
  }

  get phoneDigits() {
    return (this.selectedBorrower?.mobile || '').replace(/\D/g, '');
  }

  get hasValidPhoneNumber() {
    return this.phoneDigits.length >= 10 && this.phoneDigits.length <= 15;
  }

  get canShare() {
    return this.canShareUpdate && this.hasValidPhoneNumber;
  }

  get normalizedPhoneDigits() {
    if (this.phoneDigits.length === 10) return `91${this.phoneDigits}`;
    if (this.phoneDigits.length === 11 && this.phoneDigits.startsWith('0')) {
      return `91${this.phoneDigits.slice(1)}`;
    }
    return this.phoneDigits;
  }

  get callUri() {
    const digits = this.normalizedPhoneDigits;
    return digits ? `tel:+${digits}` : '';
  }

  get paymentPurchaseOptions() {
    const currency = new Intl.NumberFormat('en-IN', {
      style: 'currency',
      currency: 'INR',
      minimumFractionDigits: 2
    });
    const paymentAmount = Number(this.paymentAmount);
    const hasProjection = Number.isFinite(paymentAmount) && paymentAmount > 0;
    return this.openPurchases.map((purchase) => {
      const isSelected = purchase.entryId === this.selectedPaymentPurchaseId;
      const remainingAmount =
        isSelected && hasProjection
          ? Math.max(0, purchase.remainingAmount - paymentAmount)
          : purchase.remainingAmount;
      const remainingLabel =
        isSelected && hasProjection ? 'after payment' : 'remaining';
      const clearedLabel =
        isSelected && hasProjection && remainingAmount === 0 ? ' · Cleared' : '';
      return {
        label: `${purchase.transactionDate} · ${currency.format(remainingAmount)} ${remainingLabel} of ${currency.format(purchase.amount)}${clearedLabel}`,
        value: purchase.entryId
      };
    });
  }

  get hasOpenPurchases() {
    return this.openPurchases.length > 0;
  }

  get hasNoDueBalance() {
    return this.selectedBorrower && this.selectedBorrower.balance <= 0;
  }

  get hasPaymentOverpaymentWarning() {
    return (
      this.isPayment &&
      this.selectedBorrower?.balance > 0 &&
      Number(this.paymentAmount) > this.selectedBorrower.balance
    );
  }

  get isPaymentAmountInvalid() {
    if (!this.isPayment) return false;
    const balance = Number(this.selectedBorrower?.balance);
    if (!Number.isFinite(balance) || balance <= 0) return true;
    if (this.paymentAmount === '') return false;
    const amount = Number(this.paymentAmount);
    return Number.isFinite(amount) && amount > balance;
  }

  get isEntrySaveDisabled() {
    return this.savingEntry || this.isPaymentAmountInvalid;
  }

  async refresh() {
    this.loading = true;
    try {
      this.data = await getDashboard({
        periodStart: null,
        periodEnd: null,
        searchTerm: null
      });
      this.showQrFallback = false;
      this.upiIdDraft = this.data.upiId || '';
      if (this.selectedContactId) {
        this.selectedBorrower = this.data.borrowers.find(
          (customer) => customer.contactId === this.selectedContactId
        ) || this.selectedBorrower;
        await this.loadCustomerLedger();
      }
      this.errorMessage = '';
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  async handleRefresh() {
    this.closeCustomer();
    await this.refresh();
  }

  handleSearch(event) {
    this.closeCustomer();
    this.searchTerm = event.target.value;
  }

  handleCustomerSort(event) {
    this.customerSort = event.detail.value;
  }

  handleDueSearch(event) {
    this.closeCustomer();
    this.dueSearchTerm = event.target.value;
  }

  handleDueFilter(event) {
    this.dueFilter = event.detail.value;
  }

  handleUpiIdChange(event) {
    this.upiIdDraft = event.target.value;
    this.successMessage = '';
  }

  async saveUpiId() {
    this.loading = true;
    this.errorMessage = '';
    this.successMessage = '';
    try {
      await saveUpiIdSetting({ upiId: this.upiIdDraft });
      await this.refresh();
      if (!this.errorMessage) {
        this.successMessage = 'UPI ID saved.';
      }
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  reportEmailStatus = '';

  async emailReport() {
    if (this.loading) return;
    this.loading = true;
    this.reportEmailStatus = 'Sending report to staff…';
    try {
      const count = await sendReportNow();
      this.reportEmailStatus = `Report queued for ${count} staff email(s).`;
    } catch (error) {
      this.reportEmailStatus = error.body?.message || 'Could not send the report. Please try again.';
    } finally {
      this.loading = false;
    }
  }

  async generateReport() {
    this.loading = true;
    this.errorMessage = '';
    this.successMessage = '';
    try {
      const customers = await getCustomerReport();
      const exportedAt = new Date();
      const workbook = createCustomerReportXlsx(customers, exportedAt);
      if (this.reportDownloadUrl) {
        URL.revokeObjectURL(this.reportDownloadUrl);
        this.reportDownloadUrl = null;
      }
      this.reportShareStatus = '';
      this.reportBlob = workbook;
      this.reportDownloadUrl = URL.createObjectURL(workbook);
      this.reportDownloadFileName = `Nyavanandi-Wines-Customer-Report-${this.toDateKey(exportedAt)}.xlsx`;
      this.successMessage = `Report ready for ${customers.length} customers. Choose Share or Download. No copy is saved in Salesforce.`;
    } catch (error) {
      if (this.reportDownloadUrl) {
        URL.revokeObjectURL(this.reportDownloadUrl);
        this.reportDownloadUrl = null;
      }
      this.reportBlob = null;
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  get mobileReport() {
    return /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  get reportActionLabel() {
    if (this.isEmbeddedAndroid) return 'Download Excel';
    return this.mobileReport ? 'Share Excel' : 'Download Excel';
  }

  reportShareStatus = '';

  async handleReportDownload(event) {
    if (!this.mobileReport) {
      return;
    }

    if (!this.reportBlob) return;
    this.reportShareStatus = 'If no suitable app appears, use Download Excel or open the report in Chrome.';
    try {
      if (!this.isEmbeddedAndroid && typeof navigator.share === 'function' && typeof File === 'function') {
        const file = new File([this.reportBlob], this.reportDownloadFileName, {
          type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
        });
        const data = { files: [file], title: 'Nyavanandi Wines Customer Report' };
        if (typeof navigator.canShare === 'function' && navigator.canShare(data)) {
          event.preventDefault();
          await navigator.share(data);
          this.successMessage =
            'Report shared. Choose an app such as WhatsApp or Files to share or save it.';
          return;
        }
      }
      if (this.isAndroid && typeof window.showSaveFilePicker === 'function') {
        event.preventDefault();
        const handle = await window.showSaveFilePicker({ suggestedName: this.reportDownloadFileName });
        const stream = await handle.createWritable();
        await stream.write(this.reportBlob);
        await stream.close();
        this.successMessage = 'Report saved to your device.';
      }
      // Otherwise leave the local download link's default action intact.
    } catch (error) {
      if (error.name !== 'AbortError') {
        this.errorMessage = this.isAndroid
          ? 'If the download did not start, use the dashboard link below in Chrome.'
          : 'Could not open the device share sheet. Try downloading the report in a web browser.';
      }
    }
  }

  allowCleanup = false;
  reports = [];
  filesBusy = false;
  fileStatus = '';

  async clearSettled(event) {
    if (this.loading || !this.allowCleanup) return;
    const payment = event.currentTarget.dataset.payment;
    const customer = this.selectedContactId;
    const rows = this.chronologicalLedger;
    const index = rows.findIndex(entry => entry.Id === payment);
    if (index < 0) return;
    const expectedIds = rows.slice(0, index + 1).map(entry => entry.Id);
    const expectedBalance = Number(this.selectedBorrower.balance);
    const approved = await LightningConfirm.open({
      label: 'Delete settled transactions?',
      theme: 'error',
      message: 'Delete ' + expectedIds.length + ' entries for ' + this.selectedBorrower.name +
        ' through the payment dated ' + rows[index].Transaction_Date__c +
        ', including this payment? Newer entries stay. Balance remains ₹' +
        expectedBalance.toFixed(2) + '. Historical totals and future reports will change. Save an Excel copy first if needed.'
    });
    if (!approved || customer !== this.selectedContactId || this.loading) return;
    this.loading = true;
    this.errorMessage = '';
    this.successMessage = '';
    try {
      const count = await deleteSettled({ customer, payment, expectedIds, expectedBalance });
      this.ledger = [];
      this.showQrFallback = false;
      this.successMessage = count + ' settled entries deleted.';
      await this.refresh();
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  async reloadReports() {
    if (!this.filesBusy) await this.updateFiles();
  }

  async saveReportFile() {
    if (!this.filesBusy) await this.updateFiles('save');
  }

  async removeReportFile(event) {
    const documentId = event.currentTarget.dataset.document;
    const file = this.reports.find(row => row.documentId === documentId);
    if (!file?.canDelete || this.filesBusy) return;
    const approved = await LightningConfirm.open({
      label: 'Delete saved Excel file?', theme: 'error',
      message: 'Remove ' + file.title + '.xlsx from Salesforce Files for everyone? Ledger entries and downloaded copies will not change.'
    });
    if (approved && !this.filesBusy) await this.updateFiles('delete', documentId);
  }

  async updateFiles(action, documentId) {
    this.filesBusy = true;
    this.fileStatus = '';
    try {
      if (action === 'save') {
        await saveNow();
        this.fileStatus = 'Excel report saved to Salesforce Files.';
      } else if (action === 'delete') {
        await deleteReport({ documentId });
        this.fileStatus = 'Report file deleted.';
      }
      this.reports = await savedReports();
      if (!this.reports.length && !this.fileStatus) this.fileStatus = 'No saved reports yet.';
    } catch (error) {
      this.fileStatus += ' ' + (error.body?.message || error.message);
    } finally {
      this.filesBusy = false;
    }
  }

  openSavedReport(event) {
    this[NavigationMixin.Navigate]({
      type: 'standard__namedPage',
      attributes: { pageName: 'filePreview' },
      state: { selectedRecordId: event.currentTarget.dataset.document }
    });
  }

  handleTabActive(event) {
    const activeTab = event.target.value;
    if (this.activeTab && this.activeTab !== activeTab) {
      this.closeCustomer();
    }
    this.activeTab = activeTab;
    if (activeTab === 'internal') this.reloadReports();
  }

  openBorrower() {
    this.scrollToKhataTop();
    this.showBorrower = true;
    this.matches = [];
    this.selectedContactId = null;
    this.selectedContactName = '';
    this.errorMessage = '';
  }

  closeBorrower() {
    this.showBorrower = false;
  }

  async openContactEditor() {
    this.scrollToKhataTop();
    this.errorMessage = '';
    this.successMessage = '';
    this.loading = true;
    try {
      this.contactDraft = await getContactDetails({
        contactId: this.selectedContactId
      });
      this.showContactEditor = true;
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  closeContactEditor() {
    this.showContactEditor = false;
    this.contactDraft = {};
  }

  handleContactFieldChange(event) {
    const field = event.target.dataset.contactField;
    this.contactDraft = {
      ...this.contactDraft,
      [field]: event.target.value
    };
  }

  async saveContact() {
    const inputs = [...this.template.querySelectorAll('[data-contact-field]')];
    if (inputs.some((input) => !input.reportValidity())) return;

    this.loading = true;
    this.errorMessage = '';
    this.successMessage = '';
    try {
      await saveContactDetails({
        contactId: this.selectedContactId,
        firstName: this.contactDraft.firstName || null,
        lastName: this.contactDraft.lastName,
        mobile: this.contactDraft.mobile || null,
        village: this.contactDraft.village || null,
        age:
          this.contactDraft.age === '' || this.contactDraft.age == null
            ? null
            : Number(this.contactDraft.age),
        language: this.contactDraft.language || null
      });
      this.closeContactEditor();
      await this.refresh();
      if (!this.errorMessage) {
        this.successMessage = 'Customer contact updated.';
      }
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  async findMatch(event) {
    this.selectedContactId = null;
    this.selectedContactName = '';
    const mobile = (event.target.value || '').replace(/[^0-9]/g, '');
    if (mobile.length < 10) {
      this.matches = [];
      return;
    }
    try {
      this.matches = await findContacts({ mobile });
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    }
  }

  chooseMatch(event) {
    const contact = this.matches.find((match) => match.Id === event.currentTarget.dataset.id);
    this.selectedContactId = event.currentTarget.dataset.id;
    this.selectedContactName = contact?.Name || '';
    this.matches = [];
  }

  field(name) {
    return this.template.querySelector(`[data-field="${name}"]`)?.value;
  }

  entry(name) {
    return this.template.querySelector(`[data-entry="${name}"]`)?.value;
  }

  async saveBorrower() {
    const inputs = [...this.template.querySelectorAll('[data-field]')];
    if (inputs.some((input) => !input.reportValidity())) return;
    if (this.matches.length && !this.selectedContactId) {
      this.errorMessage = 'This phone number is already saved. Tap that customer instead.';
      return;
    }

    const customerName = this.selectedContactName || this.field('name');
    this.loading = true;
    this.errorMessage = '';
    try {
      const result = await saveBorrowerRecord({
        existingContactId: this.selectedContactId || null,
        firstName: null,
        lastName: this.field('name'),
        mobile: this.field('mobile'),
        village: this.field('village'),
        age: this.field('age') ? Number(this.field('age')) : null,
        language: null,
        firstSaleAmount: null,
        firstSaleDescription: null,
        firstSaleDate: null,
        firstSaleDueDate: null
      });
      this.closeBorrower();
      this.searchTerm = customerName;
      this.selectedContactId = result.contactId;
      await this.refresh();
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.loading = false;
    }
  }

  ledgerLoading = false;
  async loadCustomerLedger() {
    const id = this.selectedContactId;
    this.ledger = [];
    this.ledgerLoading = true;
    try {
      const entries = await getLedger({ contactId: id });
      if (id === this.selectedContactId) this.ledger = entries || [];
    } finally {
      if (id === this.selectedContactId) this.ledgerLoading = false;
    }
  }

  async selectBorrower(event) {
    this.showQrFallback = false;
    this.messageLanguage = 'en';
    this.selectedContactId = event.currentTarget.dataset.id;
    this.selectedBorrower = this.data.borrowers.find(
      (customer) => customer.contactId === this.selectedContactId
    );
    this.errorMessage = '';
    try {
      await this.loadCustomerLedger();
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    }
  }

  closeCustomer() {
    this.selectedContactId = null;
    this.selectedBorrower = null;
    this.ledger = [];
    this.openPurchases = [];
  }

  scrollToKhataTop() {
    this.template.host.scrollIntoView({ block: 'start', behavior: 'smooth' });
  }

  async openEntry(event) {
    this.scrollToKhataTop();
    this.entryType = event.currentTarget.dataset.type;
    this.dueDateValue = '';
    this.paymentAmount = '';
    this.errorMessage = '';
    if (this.isPayment) {
      if (!this.hasPositiveBalance) {
        this.errorMessage =
          'No amount is currently due from this customer. Payment cannot be recorded.';
        return;
      }
      this.loading = true;
      try {
        this.openPurchases = await getOpenPurchases({
          contactId: this.selectedContactId
        });
        this.selectedPaymentPurchaseId = this.openPurchases[0]?.entryId || '';
      } catch (error) {
        this.errorMessage = error.body?.message || error.message;
        return;
      } finally {
        this.loading = false;
      }
    }
    if (this.entryType === 'Credit Sale') {
      const dueDate = new Date();
      dueDate.setDate(dueDate.getDate() + 10);
      this.dueDateValue = [
        dueDate.getFullYear(),
        String(dueDate.getMonth() + 1).padStart(2, '0'),
        String(dueDate.getDate()).padStart(2, '0')
      ].join('-');
    }
    this.showEntry = true;
    this.errorMessage = '';
  }

  closeEntry() {
    this.showEntry = false;
    this.selectedPaymentPurchaseId = '';
    this.paymentAmount = '';
  }

  handlePaymentAmountChange(event) {
    this.paymentAmount = event.target.value;
    this.errorMessage = '';
  }

  handlePaymentPurchaseChange(event) {
    this.selectedPaymentPurchaseId = event.detail.value;
  }

  async saveEntry() {
    if (this.savingEntry) return;

    const amount = Number(this.entry('amount'));
    const currentBalance = Number(this.selectedBorrower?.balance);
    if (this.isPayment && (!Number.isFinite(currentBalance) || currentBalance <= 0)) {
      this.errorMessage =
        'No amount is currently due from this customer. Payment cannot be recorded.';
      return;
    }
    if (this.isPayment && amount > currentBalance) {
      this.errorMessage = 'Payment cannot exceed the current amount due.';
      return;
    }

    const inputs = [...this.template.querySelectorAll('[data-entry]')];
    if (inputs.some((input) => !input.reportValidity())) return;

    this.savingEntry = true;
    this.loading = true;
    this.errorMessage = '';
    try {
      await createEntry({
        contactId: this.selectedContactId,
        entryType: this.entryType,
        amount: Number(this.entry('amount')),
        transactionDate: null,
        dueDate: this.entry('dueDate') || null,
        description: this.entry('description') || null,
        notes: null,
        adjustmentDirection: this.entry('direction') || null,
        adjustmentReason: this.entry('reason') || null,
        appliedToEntryId:
          this.entry('appliedToEntryId') || this.selectedPaymentPurchaseId || null
      });
      this.closeEntry();
      await this.refresh();
    } catch (error) {
      this.errorMessage = error.body?.message || error.message;
    } finally {
      this.savingEntry = false;
      this.loading = false;
    }
  }

  get paymentUri() {
    return `upi://pay?pa=${encodeURIComponent(this.data.upiId)}&pn=Nyavanandi%20Wines&cu=INR`;
  }

  get qrImage() {
    const code = qrcode(0, 'M');
    code.addData(this.paymentUri);
    code.make();
    const scale = 8;
    const size = code.getModuleCount();
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = (size + 8) * scale;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = 'white';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.fillStyle = 'black';
    for (let row = 0; row < size; row++) {
      for (let col = 0; col < size; col++) {
        if (code.isDark(row, col)) ctx.fillRect((col + 4) * scale, (row + 4) * scale, scale, scale);
      }
    }
    return canvas.toDataURL('image/png');
  }

  messageLanguage = 'en';

  changeMessageLanguage(event) {
    this.messageLanguage = event.target.value;
    this.showQrFallback = false;
  }

  get latestEntry() {
    // Match the browser preview: posting time first, even for backdated entries.
    return [...this.ledger].sort((a, b) =>
      String(b.CreatedDate).localeCompare(String(a.CreatedDate)) ||
      String(b.Transaction_Date__c).localeCompare(String(a.Transaction_Date__c)) ||
      (b.Id > a.Id ? 1 : b.Id < a.Id ? -1 : 0))[0];
  }

  get canShareUpdate() {
    return this.hasPositiveBalance || (this.selectedBorrower?.balance === 0 &&
      ['Payment', 'Adjustment'].includes(this.latestEntry?.Entry_Type__c));
  }

  get includePaymentQr() {
    return this.hasPositiveBalance && Boolean(this.data.upiId);
  }

  get balanceMessage() {
    const row = this.selectedBorrower;
    const te = this.messageLanguage === 'te';
    const lines = [te ? 'నమస్కారం ' + row.name + ' గారు,' : 'Hello ' + row.name + ',', '',
      te ? 'Nyavanandi Winesలో మీ ఖాతా వివరాలు:' : 'Here is your account update from Nyavanandi Wines:'];
    const cents = amount => Math.round(Number(amount) * 100);
    const money = value => '₹' + (value / 100).toFixed(2);
    const total = cents(row.balance);
    const entry = this.latestEntry;
    const kind = entry?.Entry_Type__c;
    const value = cents(entry?.Amount__c || 0);
    const dateLabel = entry ? ' (' + entry.Transaction_Date__c + '): ' : '';
    const decrease = kind === 'Payment' || (kind === 'Adjustment' && entry.Adjustment_Direction__c === 'Decrease');
    const prior = decrease ? total + value : total - value;
    if (kind === 'Payment') {
      lines.push((te ? 'మీ చెల్లింపు అందింది' : 'Payment received') + dateLabel + money(value));
    } else if (kind === 'Credit Sale') {
      lines.push((te ? 'తాజా క్రెడిట్' : 'Latest credit') + dateLabel + money(value));
    } else if (kind === 'Adjustment') {
      const label = decrease
        ? (te ? 'సవరణతో తగ్గిన బాకీ' : 'Balance correction – decrease')
        : (te ? 'సవరణతో పెరిగిన బాకీ' : 'Balance correction – increase');
      lines.push(label + dateLabel + money(value));
    } else if (kind === 'Opening Balance') {
      lines.push((te ? 'ప్రారంభ బాకీ' : 'Opening balance') + dateLabel + money(value));
    }
    if (kind === 'Payment' || kind === 'Credit Sale' || kind === 'Adjustment') {
      lines.push((te ? 'మునుపటి బాకీ: ' : 'Previous balance: ') + money(prior));
    }
    if (total === 0) {
      lines.push(te ? 'మీ బాకీ పూర్తిగా తీరింది. ప్రస్తుతం ఎలాంటి బాకీ లేదు.' : 'Your balance is now fully cleared. Nothing is due.');
    } else if (kind === 'Payment') {
      lines.push((te ? 'ఇంకా చెల్లించవలసిన బాకీ: ' : 'Remaining balance: ') + money(total));
    } else {
      lines.push((te ? 'మొత్తం చెల్లించవలసిన బాకీ: ' : 'Total amount due: ') + money(total));
    }
    if (total > 0 && row.overdue > 0) lines.push((te ? 'ఇందులో గడువు దాటిన బాకీ: ' : 'Overdue portion of current balance: ') + money(cents(row.overdue)));
    lines.push((te ? 'తేదీ: ' : 'As of: ') + new Date(Date.now() + 330 * 60000).toISOString().slice(0, 10));
    lines.push('');
    if (this.includePaymentQr) {
      lines.push(te ? 'చెల్లించడానికి మా QR కోడ్ స్కాన్ చేయండి లేదా ఈ UPI ID వాడండి:' : 'To pay, scan our QR code or use this UPI ID:');
      lines.push(this.data.upiId);
      lines.push('');
    }
    if (kind === 'Payment' || kind === 'Adjustment') {
      lines.push(te ? 'ఖాతాలో ఏదైనా తేడా ఉంటే దయచేసి మాకు తెలియజేయండి.' : 'Please let us know if anything looks incorrect.');
    } else lines.push(te ? 'ఇప్పటికే చెల్లించి ఉంటే, దయచేసి చెల్లింపు వివరాలు పంపండి. ఖాతాలో ఏదైనా తేడా ఉంటే మాకు తెలియజేయండి.' : 'If you have already paid, please share the payment reference so we can check our records. If anything looks incorrect, please let us know.');
    lines.push('', te ? 'ధన్యవాదాలు,' : 'Thank you,', this.data.senderName, 'Nyavanandi Wines');
    return lines.join('\n');
  }

  get previewQr() {
    try {
      return this.qrImage;
    } catch {
      return null;
    }
  }

  previewIncludesMessage = false;
  get isEmbeddedAndroid() {
    return this.isAndroid && /;\s*wv\b|Salesforce|SalesforceMobileSDK/i.test(navigator.userAgent);
  }

  showQrFallback = false;

  sharePreviewUrl = '';
  shareStatus = '';

  showSharePreview(includeMessage, status) {
    this.previewIncludesMessage = includeMessage;
    const origin = this.salesforceOrigin;
    const mode = includeMessage ? 'balance' : 'qr';
    this.sharePreviewUrl = origin + '/apex/KhataShare?mode=' + mode +
      '&cid=' + encodeURIComponent(this.selectedContactId) + '&ts=' + Date.now() + '&lang=' + this.messageLanguage;
    this.shareStatus = status;
    this.showQrFallback = true;
    Promise.resolve().then(() => this.template.querySelector('[data-share-panel]')?.focus());
  }

  async copyPreviewLink() {
    const input = this.template.querySelector('[data-preview-link]');
    try {
      await navigator.clipboard.writeText(this.sharePreviewUrl);
      this.shareStatus = 'Link copied. Paste it into Chrome.';
    } catch {
      input.focus();
      input.select();
      this.shareStatus = 'Press and hold the link, copy it, then paste it into Chrome.';
    }
  }

  shareQr() {
    return this.shareAndroidQr(false);
  }

  retryDeviceShare() {
    return this.shareAndroidQr(this.previewIncludesMessage, true);
  }

  async shareAndroidQr(includeMessage, retry = false) {
    this.errorMessage = '';
    this.successMessage = '';
    this.showQrFallback = false;
    const customer = this.selectedBorrower;
    const unavailable = 'Image sharing is unavailable here. Continue in Chrome.';
    this.showSharePreview(includeMessage, 'Choose an app or continue in Chrome.');
    if (this.isEmbeddedAndroid && !retry) {
      this.shareStatus = 'Open in Chrome to choose an app and attach the QR.';
      return;
    }
    try {
      if (typeof navigator.share !== 'function' || typeof File !== 'function') {
        this.showSharePreview(includeMessage, unavailable);
        return;
      }
      const bytes = Uint8Array.from(atob(this.qrImage.split(',')[1]), c => c.charCodeAt(0));
      const files = [new File([bytes], 'Nyavanandi-Wines-UPI.png', { type: 'image/png' })];
      const payload = includeMessage ? { files, text: this.balanceMessage } : { files };
      if (typeof navigator.canShare === 'function' && !navigator.canShare(payload)) {
        this.showSharePreview(includeMessage, unavailable);
        return;
      }
      await navigator.share(payload);
      if (this.selectedBorrower === customer) this.shareStatus = 'Check your selected app. If nothing opened, continue in Chrome.';
    } catch (error) {
      if (this.selectedBorrower !== customer || !this.showQrFallback) return;
      this.showSharePreview(includeMessage, error?.name === 'AbortError'
        ? 'Sharing cancelled or no app available. You can retry in Chrome.'
        : unavailable);
    }
  }

  async shareWithDevice() {
    if (this.isAndroid && this.includePaymentQr) {
      return this.shareAndroidQr(true);
    }
    this.errorMessage = '';
    this.successMessage = '';
    if (typeof navigator.share !== 'function') {
      this.openWhatsAppShare();
      this.successMessage =
        'Opening WhatsApp with your message.';
      return;
    }
    try {
      const payload = { text: this.balanceMessage };
      if (this.includePaymentQr) {
        if (typeof navigator.canShare === 'function' && typeof File === 'function') {
          const bytes = Uint8Array.from(atob(this.qrImage.split(',')[1]), (char) =>
            char.charCodeAt(0)
          );
          const files = [new File([bytes], 'Nyavanandi-Wines-UPI.png', { type: 'image/png' })];
          const filePayload = { ...payload, files };
          if (navigator.canShare(filePayload)) {
            await navigator.share(filePayload);
            return;
          }
        }
      }
      await navigator.share(payload);
    } catch (error) {
      if (error.name !== 'AbortError') {
        this.openWhatsAppShare();
        this.successMessage =
          'Opening WhatsApp with your message.';
      }
    }
  }

  openWhatsAppShare() {
    const phone = this.hasValidPhoneNumber ? this.normalizedPhoneDigits : '';
    const url = phone
      ? `https://wa.me/${phone}?text=${encodeURIComponent(this.balanceMessage)}`
      : `https://wa.me/?text=${encodeURIComponent(this.balanceMessage)}`;
    this[NavigationMixin.Navigate]({
      type: 'standard__webPage',
      attributes: { url }
    });
  }

  async copyQr() {
    this.errorMessage = '';
    this.successMessage = '';
    try {
      await this.copyQrToClipboard();
      this.successMessage = 'QR image copied. Open WhatsApp and paste it into the chat.';
    } catch {
      this.errorMessage =
        'Could not copy the QR image on this device. Try opening Share and choosing WhatsApp.';
    }
  }

  async shareBalance() {
    this.errorMessage = '';
    this.successMessage = '';
    if (!this.hasValidPhoneNumber) {
      this.errorMessage = 'Add a valid phone number to this customer before sharing on WhatsApp.';
      return;
    }

    if (this.isAndroid || !this.hasPositiveBalance) {
      this.openWhatsAppShare();
      return;
    }
    if (this.includePaymentQr) {
      try {
        await this.copyQrToClipboard();
      } catch {
        this.errorMessage = 'This device could not copy the QR image. Try Share and choose WhatsApp to include it.';
      }
    } else {
      this.errorMessage = 'No UPI ID is configured, so WhatsApp will open with the message only.';
    }

    this.openWhatsAppShare();
  }

  async copyQrToClipboard() {
    if (
      !navigator.clipboard ||
      typeof navigator.clipboard.write !== 'function' ||
      typeof ClipboardItem !== 'function'
    ) {
      throw new Error('Image clipboard is not supported in this browser.');
    }
    const bytes = Uint8Array.from(atob(this.qrImage.split(',')[1]), char => char.charCodeAt(0));
    const image = new Blob([bytes], { type: 'image/png' });
    await navigator.clipboard.write([
      new ClipboardItem({ 'image/png': image })
    ]);
  }
}
