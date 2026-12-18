import mayDeleteEntries from '@salesforce/apex/KhataMaintenance.mayDeleteEntries';
import deleteSettled from '@salesforce/apex/KhataMaintenance.deleteSettled';
import saveNow from '@salesforce/apex/KhataMaintenance.saveNow';
import savedReports from '@salesforce/apex/KhataMaintenance.savedReports';
import deleteReport from '@salesforce/apex/KhataMaintenance.deleteReport';
import LightningConfirm from 'lightning/confirm';
import { createElement } from 'lwc';
import KhataDashboard from 'c/khataDashboard';
import getDashboard from '@salesforce/apex/KhataController.getDashboard';
import getCustomerReport from '@salesforce/apex/KhataController.getCustomerReport';
import sendReportNow from '@salesforce/apex/KhataController.sendReportNow';

jest.mock('@salesforce/apex/KhataController.sendReportNow',
  () => ({ default: jest.fn() }), { virtual: true });
import getLedger from '@salesforce/apex/KhataController.getLedger';
import getOpenPurchases from '@salesforce/apex/KhataController.getOpenPurchases';
import createEntry from '@salesforce/apex/KhataController.createEntry';
import getContactDetails from '@salesforce/apex/KhataController.getContactDetails';
import saveContactDetails from '@salesforce/apex/KhataController.saveContactDetails';

jest.mock(
  '@salesforce/apex/KhataController.getDashboard',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.getCustomerReport',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.getLedger',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.getOpenPurchases',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.createEntry',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.getContactDetails',
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  '@salesforce/apex/KhataController.saveContactDetails',
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const flushPromises = () => Promise.resolve().then(() => Promise.resolve());

const dashboardCustomer = (contactId, name, balance, overrides = {}) => ({
  contactId,
  name,
  mobile: '',
  balance,
  activityCount: 0,
  totalCredit: balance,
  lastPaymentAmount: 0,
  oldestCreditDate: balance > 0 ? '2026-12-01' : null,
  oldestCreditBalance: balance > 0 ? balance : 0,
  earliestDueDate: null,
  earliestDueAmount: 0,
  overdue: 0,
  noDue: balance > 0 ? balance : 0,
  age1To7: 0,
  age8To30: 0,
  ageOver30: 0,
  overdueDays: 0,
  highBalance: balance >= 5000,
  ...overrides
});

jest.mock('@salesforce/apex/KhataMaintenance.mayDeleteEntries', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/KhataMaintenance.deleteSettled', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/KhataMaintenance.saveNow', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/KhataMaintenance.savedReports', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('@salesforce/apex/KhataMaintenance.deleteReport', () => ({ default: jest.fn() }), { virtual: true });
jest.mock('lightning/confirm', () => ({ open: jest.fn() }), { virtual: true });

const dashboardResult = (balance = 0, borrowers) => ({
  senderName: 'Staff',
  upiId: null,
  outstanding: balance,
  overdue: 0,
  noDue: 0,
  age1To7: 0,
  age8To30: 0,
  ageOver30: 0,
  collections: 0,
  borrowers: borrowers || [
    dashboardCustomer('contact-1', 'Report Customer', balance, {
      totalCredit: 0,
      oldestCreditBalance: 0,
      earliestDueAmount: 0,
      noDue: 0,
      highBalance: false
    })
  ],
  activity: []
});

describe('khata dashboard actions', () => {
  let element;
  let originalShareDescriptor;
  let originalCanShareDescriptor;
  let originalUserAgentDescriptor;

  beforeEach(() => {
    mayDeleteEntries.mockResolvedValue(true);
    savedReports.mockResolvedValue([]);
    LightningConfirm.open.mockResolvedValue(false);
    originalShareDescriptor = Object.getOwnPropertyDescriptor(navigator, 'share');
    originalCanShareDescriptor = Object.getOwnPropertyDescriptor(
      navigator,
      'canShare'
    );
    originalUserAgentDescriptor = Object.getOwnPropertyDescriptor(
      navigator,
      'userAgent'
    );
    getDashboard.mockResolvedValue(dashboardResult());
    getCustomerReport.mockResolvedValue([]);
    getLedger.mockResolvedValue([]);
    getOpenPurchases.mockResolvedValue([]);
    getContactDetails.mockResolvedValue({
      contactId: 'contact-1',
      firstName: 'Report',
      lastName: 'Customer',
      mobile: '9876543210',
      village: 'Old Village',
      age: 24,
      language: 'Hindi'
    });
    saveContactDetails.mockResolvedValue();
    Object.defineProperty(URL, 'createObjectURL', {
      configurable: true,
      value: jest.fn(() => 'blob:customer-report')
    });
    Object.defineProperty(URL, 'revokeObjectURL', {
      configurable: true,
      value: jest.fn()
    });

    element = createElement('c-khata-dashboard', { is: KhataDashboard });
    element.scrollIntoView = jest.fn();
    document.body.appendChild(element);
  });

  afterEach(() => {
    document.body.removeChild(element);
    jest.clearAllMocks();
    if (originalShareDescriptor) {
      Object.defineProperty(navigator, 'share', originalShareDescriptor);
    } else {
      delete navigator.share;
    }
    if (originalCanShareDescriptor) {
      Object.defineProperty(navigator, 'canShare', originalCanShareDescriptor);
    } else {
      delete navigator.canShare;
    }
    if (originalUserAgentDescriptor) {
      Object.defineProperty(navigator, 'userAgent', originalUserAgentDescriptor);
    }
  });

  it('emails staff once while pending and reports the recipient count', async () => {
    await flushPromises();
    sendReportNow.mockResolvedValue(3);
    const button = element.shadowRoot.querySelector('[data-action="email-report"]');
    button.click();
    button.click();
    await flushPromises();
    expect(sendReportNow).toHaveBeenCalledTimes(1);
    expect(element.shadowRoot.textContent).toContain('Report queued for 3');
    expect(button.disabled).toBe(false);
  });

  it('shows a direct download link after preparing the report', async () => {
    await flushPromises();
    const generateButton = element.shadowRoot.querySelector(
      'section[aria-label="Download customer report"] lightning-button:not([data-action])'
    );
    expect(generateButton).not.toBeNull();

    generateButton.click();
    await flushPromises();

    const downloadLink = element.shadowRoot.querySelector('a[download]');
    expect(getCustomerReport).toHaveBeenCalledTimes(1);
    expect(downloadLink).not.toBeNull();
    expect(downloadLink.href).toContain('blob:customer-report');
    expect(downloadLink.download).toMatch(/^Nyavanandi-Wines-Customer-Report-.*\.xlsx$/);
  });

  it('shares the report as a file on devices with native file sharing', async () => {
    const share = jest.fn().mockResolvedValue();
    Object.defineProperty(navigator, 'userAgent', {
      configurable: true,
      value: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)'
    });
    Object.defineProperty(navigator, 'share', {
      configurable: true,
      value: share
    });
    Object.defineProperty(navigator, 'canShare', {
      configurable: true,
      value: jest.fn(() => true)
    });
    await flushPromises();
    element.shadowRoot
      .querySelector(
        'section[aria-label="Download customer report"] lightning-button:not([data-action])'
      )
      .click();
    await flushPromises();

    const downloadLink = element.shadowRoot.querySelector('a[download]');
    const clickEvent = new MouseEvent('click', {
      bubbles: true,
      cancelable: true
    });
    downloadLink.dispatchEvent(clickEvent);
    await flushPromises();

    expect(clickEvent.defaultPrevented).toBe(true);
    expect(share).toHaveBeenCalledTimes(1);
    const [shareData] = share.mock.calls[0];
    expect(shareData.files[0].name).toMatch(
      /^Nyavanandi-Wines-Customer-Report-.*\.xlsx$/
    );
    expect(element.shadowRoot.textContent).toContain(
      'Choose an app such as WhatsApp or Files'
    );
  });

  it('keeps direct report downloads on laptops with native file sharing', async () => {
    const share = jest.fn().mockResolvedValue();
    Object.defineProperty(navigator, 'userAgent', {
      configurable: true,
      value: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
    });
    Object.defineProperty(navigator, 'share', {
      configurable: true,
      value: share
    });
    Object.defineProperty(navigator, 'canShare', {
      configurable: true,
      value: jest.fn(() => true)
    });
    await flushPromises();
    element.shadowRoot
      .querySelector(
        'section[aria-label="Download customer report"] lightning-button:not([data-action])'
      )
      .click();
    await flushPromises();

    const downloadLink = element.shadowRoot.querySelector('a[download]');
    const clickEvent = new MouseEvent('click', {
      bubbles: true,
      cancelable: true
    });
    downloadLink.dispatchEvent(clickEvent);

    expect(share).not.toHaveBeenCalled();
    expect(clickEvent.defaultPrevented).toBe(false);
  });

  it('shares the report from Android when native file sharing is available', async () => {
    const share = jest.fn().mockResolvedValue();
    Object.defineProperty(navigator, 'userAgent', {
      configurable: true,
      value: 'Mozilla/5.0 (Linux; Android 14; Pixel 8)'
    });
    Object.defineProperty(navigator, 'share', {
      configurable: true,
      value: share
    });
    Object.defineProperty(navigator, 'canShare', {
      configurable: true,
      value: jest.fn(() => true)
    });
    await flushPromises();
    element.shadowRoot
      .querySelector(
        'section[aria-label="Download customer report"] lightning-button:not([data-action])'
      )
      .click();
    await flushPromises();

    const downloadLink = element.shadowRoot.querySelector('a[download]');
    const clickEvent = new MouseEvent('click', {
      bubbles: true,
      cancelable: true
    });
    downloadLink.dispatchEvent(clickEvent);

    expect(share).toHaveBeenCalledTimes(1);
    expect(clickEvent.defaultPrevented).toBe(true);
    expect(share.mock.calls[0][0].files[0].name).toMatch(
      /^Nyavanandi-Wines-Customer-Report-.*\.xlsx$/
    );
  });

  it('falls back to a direct report download on Android when file sharing is unavailable', async () => {
    const share = jest.fn();
    Object.defineProperty(navigator, 'userAgent', {
      configurable: true,
      value: 'Mozilla/5.0 (Linux; Android 14; Pixel 8)'
    });
    Object.defineProperty(navigator, 'share', {
      configurable: true,
      value: share
    });
    Object.defineProperty(navigator, 'canShare', {
      configurable: true,
      value: jest.fn(() => false)
    });
    await flushPromises();
    element.shadowRoot
      .querySelector(
        'section[aria-label="Download customer report"] lightning-button:not([data-action])'
      )
      .click();
    await flushPromises();

    const downloadLink = element.shadowRoot.querySelector('a[download]');
    const clickEvent = new MouseEvent('click', {
      bubbles: true,
      cancelable: true
    });
    downloadLink.dispatchEvent(clickEvent);

    expect(share).not.toHaveBeenCalled();
    expect(clickEvent.defaultPrevented).toBe(false);
  });

  it('saves the generated workbook locally when Android exposes a save picker', async () => {
    Object.defineProperty(navigator, 'userAgent', {
      configurable: true, value: 'Mozilla/5.0 (Linux; Android 14; Pixel Build/ABC; wv)'
    });
    const stream = { write: jest.fn(), close: jest.fn() };
    window.showSaveFilePicker = jest.fn().mockResolvedValue({
      createWritable: jest.fn().mockResolvedValue(stream)
    });
    try {
      await flushPromises();
      element.shadowRoot.querySelector('section[aria-label="Download customer report"] lightning-button:not([data-action])').click();
      await flushPromises();
      const link = element.shadowRoot.querySelector('a[download]');
      const click = new MouseEvent('click', { cancelable: true });
      link.dispatchEvent(click);
      await flushPromises();
      await flushPromises();
      expect(click.defaultPrevented).toBe(true);
      expect(window.showSaveFilePicker).toHaveBeenCalledWith({ suggestedName: link.download });
      expect(stream.write).toHaveBeenCalledWith(expect.any(Blob));
      expect(stream.close).toHaveBeenCalled();
      expect(element.shadowRoot.querySelector('input[readonly]').value)
        .toBe(window.location.origin + '/apex/KhataExcel');
    } finally {
      delete window.showSaveFilePicker;
    }
  });

  it('moves high balances into the Open credit priority filter', async () => {
    document.body.removeChild(element);
    getDashboard.mockResolvedValue(
      dashboardResult(0, [
        dashboardCustomer('high-1', 'High Balance', 7000),
        dashboardCustomer('low-1', 'Low Balance', 4000)
      ])
    );
    element = createElement('c-khata-dashboard', { is: KhataDashboard });
    element.scrollIntoView = jest.fn();
    document.body.appendChild(element);
    await flushPromises();

    const filter = Array.from(
      element.shadowRoot.querySelectorAll('lightning-combobox')
    ).find((combobox) => combobox.label === 'Filter open credits');
    expect(filter.options).toContainEqual(
      expect.objectContaining({ label: 'High amount due', value: 'highAmount' })
    );
    filter.dispatchEvent(
      new CustomEvent('change', { detail: { value: 'highAmount' } })
    );
    await flushPromises();

    const customerButtons = element.shadowRoot.querySelectorAll(
      '.priority-customer-list lightning-button'
    );
    expect(customerButtons).toHaveLength(1);
    expect(customerButtons[0].label).toBe('High Balance');
  });

  it('lists customers with sortable due amounts and opens the existing detail view', async () => {
    document.body.removeChild(element);
    getDashboard.mockResolvedValue(
      dashboardResult(0, [
        dashboardCustomer('zeta-id', 'Zeta', 300),
        dashboardCustomer('alpha-id', 'Alpha', 500),
        dashboardCustomer('beta-id', 'Beta', 0)
      ])
    );
    element = createElement('c-khata-dashboard', { is: KhataDashboard });
    element.scrollIntoView = jest.fn();
    document.body.appendChild(element);
    await flushPromises();

    const customersList = element.shadowRoot.querySelector('.customer-directory');
    expect(customersList).not.toBeNull();
    expect(
      customersList.querySelectorAll('.customer-directory-row')
    ).toHaveLength(3);
    expect(
      Array.from(
        customersList.querySelectorAll(
          '.customer-directory-row lightning-button'
        )
      ).map((button) => button.label)
    ).toEqual(['Alpha', 'Zeta', 'Beta']);
    expect(
      customersList.querySelectorAll(
        '.customer-directory-row lightning-formatted-number'
      )
    ).toHaveLength(3);

    const sort = Array.from(
      element.shadowRoot.querySelectorAll('lightning-combobox')
    ).find((combobox) => combobox.label === 'Sort customers');
    sort.dispatchEvent(new CustomEvent('change', { detail: { value: 'nameAsc' } }));
    await flushPromises();
    const customerButtons = customersList.querySelectorAll(
      '.customer-directory-row lightning-button'
    );
    expect(Array.from(customerButtons).map((button) => button.label)).toEqual([
      'Alpha',
      'Beta',
      'Zeta'
    ]);

    customerButtons[0].click();
    await flushPromises();
    expect(getLedger).toHaveBeenCalledWith({ contactId: 'alpha-id' });
    expect(
      element.shadowRoot.querySelector(
        'section[aria-label="Customer details"]'
      )
    ).not.toBeNull();
  });

  async function prepareQr(platform, supported, balance = 250) {
    document.body.removeChild(element);
    const share = jest.fn().mockResolvedValue();
    Object.defineProperty(navigator, 'userAgent', { configurable: true, value: platform });
    Object.defineProperty(navigator, 'share', { configurable: true, value: share });
    Object.defineProperty(navigator, 'canShare', { configurable: true, value: () => supported });
    jest.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ fillRect: jest.fn() });
    jest.spyOn(HTMLCanvasElement.prototype, 'toDataURL').mockReturnValue('data:image/png;base64,iVBORw==');
    getDashboard.mockResolvedValue({
      ...dashboardResult(balance, [dashboardCustomer('a', 'Customer A', balance, { mobile: '9876543210' })]),
      upiId: 'shop@upi'
    });
    element = createElement('c-khata-dashboard', { is: KhataDashboard });
    document.body.appendChild(element);
    await flushPromises();
    element.shadowRoot.querySelector('.customer-list lightning-button').click();
    await flushPromises();
    const button = label => Array.from(element.shadowRoot.querySelectorAll('.actions lightning-button'))
      .find(item => item.label === label);
    return { button, share };
  }

  afterEach(() => jest.restoreAllMocks());

  it('shares the Android QR with a message or as an image alone', async () => {
    const { button, share } = await prepareQr('Android', true);
    expect(button('Copy QR')).toBeUndefined();
    button('Share').click();
    await flushPromises();
    button('Share QR').click();
    await flushPromises();
    expect(share).toHaveBeenCalledTimes(2);
    expect(share.mock.calls[0][0].text).toContain('Customer A');
    expect(share.mock.calls[0][0].text).toContain('payment reference');
    expect(share.mock.calls[0][0].text).toContain('shop@upi');
    expect(share.mock.calls[1][0].text).toBeUndefined();
    for (const [payload] of share.mock.calls) {
      expect(payload.files[0].type).toBe('image/png');
      expect(payload.files[0].size).toBeGreaterThan(0);
    }
  });

  it('shows the QR instead of falling back to text on Android', async () => {
    const { button, share } = await prepareQr('Android', false);
    button('Share').click();
    await flushPromises();
    expect(share).not.toHaveBeenCalled();
    expect(element.shadowRoot.querySelector('img[alt="UPI payment QR"]')).not.toBeNull();
  });

  it('offers a staff preview without putting the draft in the URL when Web Share is absent', async () => {
    const { button } = await prepareQr('Android', true);
    delete navigator.share;
    for (const [label, mode] of [['Share', 'balance'], ['Share QR', 'qr']]) {
      button(label).click();
      await flushPromises();
      const link = element.shadowRoot.querySelector('[data-preview-link]').value;
      expect(link).toContain('/apex/KhataShare?mode=' + mode + '&cid=a&ts=');
      expect(link).not.toMatch(/Customer|9876543210|shop@upi/);
    }
  });

  it('offers a manual retry without automatically redirecting after cancellation', async () => {
    const { button, share } = await prepareQr('Android', true);
    share.mockRejectedValueOnce({ name: 'AbortError' });
    button('Share QR').click();
    await flushPromises();
    expect(element.shadowRoot.querySelector('[data-preview-link]').value).toContain('mode=qr');
    expect(share).toHaveBeenCalledTimes(1);
  });
  it('shows a Telugu draft and a browser link in the embedded Android app', async () => {
    getLedger.mockResolvedValueOnce([
      { Id: '2', Entry_Type__c: 'Payment', Amount__c: 50, Transaction_Date__c: '2026-12-18', CreatedBy: { Name: 'Test' }, LastModifiedBy: { Name: 'Test' }, LastModifiedDate: '2026-12-18', CreatedDate: '2026-12-18' },
      { Id: '1', Entry_Type__c: 'Credit Sale', Amount__c: 100, CreatedBy: { Name: 'Test' }, LastModifiedBy: { Name: 'Test' }, LastModifiedDate: '2026-12-17', Transaction_Date__c: '2026-12-17', CreatedDate: '2026-12-17' }
    ]);
    const { button, share } = await prepareQr('Android; wv', true);
    const selector = element.shadowRoot.querySelector('select.slds-select option[value="te"]').parentElement;
    selector.value = 'te';
    selector.dispatchEvent(new Event('change'));
    button('Share').click();
    await flushPromises();
    expect(share).not.toHaveBeenCalled();
    expect(element.shadowRoot.querySelector('[data-preview-link]').value).toContain('lang=te');
    const draft = element.shadowRoot.querySelector('[data-share-panel]').textContent;
    expect(draft).toContain('మీ చెల్లింపు అందింది');
    expect(draft).toContain('మునుపటి బాకీ: ₹300.00');
    expect(draft).toContain('ఇంకా చెల్లించవలసిన బాకీ: ₹250.00');
    expect(draft).not.toContain('తాజా క్రెడిట్');
    expect(draft).not.toContain('ఇప్పటికే చెల్లించి');
  });

  const transaction = (type, direction) => ({
    Id: 'entry', Entry_Type__c: type, Adjustment_Direction__c: direction,
    Amount__c: 100, Transaction_Date__c: '2026-12-18',
    CreatedDate: '2026-12-18', LastModifiedDate: '2026-12-18',
    CreatedBy: { Name: 'Staff' }, LastModifiedBy: { Name: 'Staff' }
  });

  it.each(['Android', 'iPhone'])('shares a text-only receipt on %s when paid in full', async platform => {
    getLedger.mockResolvedValueOnce([transaction('Payment')]);
    const { button, share } = await prepareQr(platform, true, 0);
    expect(button('Share on WhatsApp')).toBeDefined();
    expect(button('Add payment')).toBeUndefined();
    expect(button('Share QR')).toBeUndefined();
    expect(button('Copy QR')).toBeUndefined();
    button('Share').click();
    await flushPromises();
    const payload = share.mock.calls[0][0];
    expect(payload.text).toContain('Payment received');
    expect(payload.text).toContain('Previous balance: ₹100.00');
    expect(payload.text).toContain('Nothing is due');
    expect(payload.text).not.toMatch(/shop@upi|QR code|already paid/);
    expect(payload.files).toBeUndefined();
  });

  it.each([
    ['Credit Sale', null, 'Latest credit', 'Previous balance: ₹150.00'],
    ['Payment', null, 'Payment received', 'Remaining balance: ₹250.00'],
    ['Adjustment', 'Decrease', 'correction – decrease', 'Previous balance: ₹350.00'],
    ['Adjustment', 'Increase', 'correction – increase', 'Previous balance: ₹150.00'],
    ['Opening Balance', null, 'Opening balance', 'Total amount due: ₹250.00']
  ])('shares the latest %s (%s) with the correct balance', async (type, direction, label, amount) => {
    getLedger.mockResolvedValueOnce([transaction(type, direction)]);
    const { button, share } = await prepareQr('Android', true);
    button('Share').click();
    await flushPromises();
    const payload = share.mock.calls[0][0];
    expect(payload.text).toContain(label);
    expect(payload.text).toContain(amount);
    expect(payload.files[0].type).toBe('image/png');
  });

  it('confirms only the settled prefix and keeps newer debt', async () => {
    getLedger.mockResolvedValueOnce([
      { ...transaction('Credit Sale'), Id: '3', Amount__c: 45 },
      { ...transaction('Payment'), Id: '2', Amount__c: 70 },
      { ...transaction('Payment'), Id: '15', Amount__c: 30 },
      { ...transaction('Credit Sale'), Id: '1' }
    ]);
    await prepareQr('Android', true, 45);
    const buttons = element.shadowRoot.querySelectorAll('[data-payment]');
    expect(buttons).toHaveLength(1);
    expect(buttons[0].dataset.payment).toBe('2');
    buttons[0].click();
    await flushPromises();
    expect(deleteSettled).not.toHaveBeenCalled();
    LightningConfirm.open.mockResolvedValueOnce(true);
    deleteSettled.mockResolvedValueOnce(3);
    buttons[0].click();
    await flushPromises();
    expect(deleteSettled).toHaveBeenCalledWith({
      customer: 'a', payment: '2', expectedIds: ['1', '15', '2'], expectedBalance: 45
    });
  });

  it('saves a report and requires confirmation before removing its file', async () => {
    await flushPromises();
    const button = label => Array.from(element.shadowRoot.querySelectorAll('lightning-button'))
      .find(item => item.label === label);
    savedReports.mockResolvedValueOnce([{documentId:'file1',title:'Noon',canDelete:true}]);
    button('Save report now').click();
    await flushPromises();
    expect(saveNow).toHaveBeenCalledTimes(1);
    button('Delete file').click();
    await flushPromises();
    expect(deleteReport).not.toHaveBeenCalled();
    LightningConfirm.open.mockResolvedValueOnce(true);
    button('Delete file').click();
    await flushPromises();
    expect(deleteReport).toHaveBeenCalledWith({documentId:'file1'});
  });

  it('retains Copy QR on iPhone', async () => {
    const { button } = await prepareQr('iPhone', true);
    expect(button('Copy QR')).toBeDefined();
    expect(button('Share QR')).toBeUndefined();
  });

  it('hides Add payment when the customer has no amount due', async () => {
    await flushPromises();
    expect(
      element.shadowRoot.querySelector(
        '.actions lightning-button[data-type="Payment"]'
      )
    ).toBeNull();
  });

  it('lets staff edit a selected contact from the customer details', async () => {
    await flushPromises();
    element.shadowRoot
      .querySelector('.customer-list lightning-button')
      .click();
    await flushPromises();

    const actions = element.shadowRoot.querySelector('.actions');
    const actionControls = Array.from(
      actions.querySelectorAll('lightning-button, a')
    );
    const editContactButton = actions.querySelector(
      'lightning-button[data-action="edit-contact"]'
    );
    expect(actionControls[actionControls.length - 1]).toBe(editContactButton);
    editContactButton.click();
    await flushPromises();

    expect(getContactDetails).toHaveBeenCalledWith({ contactId: 'contact-1' });
    expect(element.scrollIntoView).toHaveBeenCalledWith({
      block: 'start',
      behavior: 'smooth'
    });
    const dialog = Array.from(
      element.shadowRoot.querySelectorAll('[role="dialog"]')
    ).find((candidate) =>
      candidate.textContent.includes('Edit customer contact')
    );
    expect(dialog).not.toBeNull();
    dialog.querySelectorAll('[data-contact-field]').forEach((input) => {
      input.reportValidity = jest.fn(() => true);
    });
    expect(
      dialog.querySelector('[data-contact-field="lastName"]').value
    ).toBe('Customer');

    const lastNameInput = dialog.querySelector(
      '[data-contact-field="lastName"]'
    );
    lastNameInput.value = 'Updated Customer';
    lastNameInput.dispatchEvent(new CustomEvent('change'));
    dialog.querySelector('[data-action="save-contact"]').click();
    await flushPromises();
    await flushPromises();

    expect(saveContactDetails).toHaveBeenCalledWith({
      contactId: 'contact-1',
      firstName: 'Report',
      lastName: 'Updated Customer',
      mobile: '9876543210',
      village: 'Old Village',
      age: 24,
      language: 'Hindi'
    });
    expect(
      Array.from(element.shadowRoot.querySelectorAll('[role="dialog"]')).find(
        (candidate) =>
          candidate.textContent.includes('Edit customer contact')
      )
    ).toBeUndefined();
    expect(element.shadowRoot.textContent).toContain(
      'Customer contact updated.'
    );
  });

  it('blocks payments above due while allowing the exact due amount', async () => {
    document.body.removeChild(element);
    getDashboard.mockResolvedValue(dashboardResult(100));
    element = createElement('c-khata-dashboard', { is: KhataDashboard });
    element.scrollIntoView = jest.fn();
    document.body.appendChild(element);
    await flushPromises();

    element.shadowRoot.querySelector('.customer-list lightning-button').click();
    await flushPromises();
    element.shadowRoot
      .querySelector('.actions lightning-button[data-type="Payment"]')
      .click();
    await flushPromises();

    const amountInput = element.shadowRoot.querySelector('[data-entry="amount"]');
    element.shadowRoot.querySelectorAll('[data-entry]').forEach((field) => {
      field.reportValidity = jest.fn(() => true);
    });
    amountInput.value = '100.01';
    amountInput.dispatchEvent(new CustomEvent('change'));
    await flushPromises();

    const overpaymentSaveButton = element.shadowRoot.querySelectorAll(
      '[role="dialog"] footer lightning-button'
    )[1];
    expect(overpaymentSaveButton.disabled).toBe(true);
    expect(
      element.shadowRoot.querySelector('.slds-alert_error').textContent
    ).toContain('Payment cannot exceed the current amount due');
    overpaymentSaveButton.click();
    expect(createEntry).not.toHaveBeenCalled();

    amountInput.value = '100';
    amountInput.dispatchEvent(new CustomEvent('change'));
    await flushPromises();
    const exactDueSaveButton = element.shadowRoot.querySelectorAll(
      '[role="dialog"] footer lightning-button'
    )[1];
    expect(exactDueSaveButton.disabled).toBe(false);
    exactDueSaveButton.click();
    await flushPromises();
    expect(createEntry).toHaveBeenCalledTimes(1);
    expect(createEntry.mock.calls[0][0].amount).toBe(100);
  });

  it('submits a credit entry only once for rapid repeated Save taps', async () => {
    let resolveCreateEntry;
    createEntry.mockReturnValue(
      new Promise((resolve) => {
        resolveCreateEntry = resolve;
      })
    );
    await flushPromises();

    element.shadowRoot.querySelector('.customer-list lightning-button').click();
    await flushPromises();
    element.shadowRoot
      .querySelector('.actions lightning-button[data-type="Credit Sale"]')
      .click();
    await flushPromises();

    const entryFields = element.shadowRoot.querySelectorAll('[data-entry]');
    entryFields.forEach((field) => {
      field.reportValidity = jest.fn(() => true);
    });
    element.shadowRoot.querySelector('[data-entry="amount"]').value = '100';
    const saveButton = element.shadowRoot.querySelectorAll(
      '[role="dialog"] footer lightning-button'
    )[1];
    saveButton.click();
    saveButton.click();

    expect(createEntry).toHaveBeenCalledTimes(1);
    resolveCreateEntry('entry-1');
    await flushPromises();
    await flushPromises();
  });
});
