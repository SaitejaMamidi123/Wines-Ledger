import { createElement } from 'lwc';
import KhataDashboard from 'c/khataDashboard';
import getDashboard from '@salesforce/apex/KhataController.getDashboard';
import getCustomerReport from '@salesforce/apex/KhataController.getCustomerReport';
import getLedger from '@salesforce/apex/KhataController.getLedger';
import getOpenPurchases from '@salesforce/apex/KhataController.getOpenPurchases';
import createEntry from '@salesforce/apex/KhataController.createEntry';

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

  it('shows a direct download link after preparing the report', async () => {
    await flushPromises();
    const generateButton = element.shadowRoot.querySelector(
      'section[aria-label="Download customer report"] lightning-button'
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
        'section[aria-label="Download customer report"] lightning-button'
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
      'choose Save to Files to keep a copy'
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
        'section[aria-label="Download customer report"] lightning-button'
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

  it('hides Add payment when the customer has no amount due', async () => {
    await flushPromises();
    expect(
      element.shadowRoot.querySelector(
        '.actions lightning-button[data-type="Payment"]'
      )
    ).toBeNull();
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
