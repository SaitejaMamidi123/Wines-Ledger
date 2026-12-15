import {
  buildSummaryWorksheetXml,
  buildWorksheetXml,
  createCustomerReportXlsx
} from "../reportWorkbook";

describe("customer report workbook", () => {
  it("color-codes due totals and ledger entries", () => {
    const worksheet = buildWorksheetXml([
      {
        name: "A&B Wines",
        mobile: "98765 43210",
        dueAmount: 250,
        entries: [
          {
            entryType: "Credit Sale",
            amount: 500,
            transactionDate: "2026-12-01",
            description: "Red wine"
          },
          {
            entryType: "Payment",
            amount: 250,
            transactionDate: "2026-12-02",
            appliedToEntryId: "a0B000000000001"
          },
          {
            entryType: "Adjustment",
            adjustmentDirection: "Decrease",
            amount: 10,
            transactionDate: "2026-12-03"
          }
        ]
      },
      {
        name: "Paid Customer",
        mobile: "98765 00000",
        dueAmount: 0,
        entries: []
      }
    ]);

    expect(worksheet).toContain("Customer Name");
    expect(worksheet).toContain("Phone Number");
    expect(worksheet).toContain("Due Amount (₹)");
    expect(worksheet).toContain("A&amp;B Wines");
    expect(worksheet).toContain('<c r="C2" s="5" t="n"><v>250</v></c>');
    expect(worksheet).toContain('<c r="C3" s="6" t="n"><v>0</v></c>');
    expect(worksheet).toContain('<c r="D2" s="2" t="inlineStr">');
    expect(worksheet).toContain('<c r="E2" s="3" t="inlineStr">');
    expect(worksheet).toContain('<c r="F2" s="3" t="inlineStr">');
    expect(worksheet).toContain("Details: Red wine");
    expect(worksheet).not.toContain("Applied to entry");
    expect(worksheet).not.toContain("a0B000000000001");
    expect(worksheet).toContain('<pane xSplit="3" ySplit="1"');
  });

  it("creates a downloadable workbook with summary and detail sheets", async () => {
    const workbook = createCustomerReportXlsx([]);

    expect(workbook).toBeInstanceOf(Blob);
    expect(workbook.type).toBe("application/octet-stream");
    expect(workbook.size).toBeGreaterThan(0);
    const workbookContents = await new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () =>
        resolve(Buffer.from(reader.result).toString("utf8"));
      reader.onerror = () => reject(reader.error);
      reader.readAsArrayBuffer(workbook);
    });
    expect(workbookContents).toContain(
      '<sheet name="Summary" sheetId="1" r:id="rId1"/>'
    );
    expect(workbookContents).toContain(
      '<sheet name="Customer Report" sheetId="2" r:id="rId2"/>'
    );
  });

  it("adds total due, customer count, and export time to a summary sheet", () => {
    const worksheet = buildSummaryWorksheetXml(
      [
        { dueAmount: 250 },
        { dueAmount: 0 },
        { dueAmount: -25 }
      ],
      new Date("2026-12-16T08:30:00.000Z")
    );

    expect(worksheet).toContain("Total Due Amount (₹)");
    expect(worksheet).toContain('<c r="B3" s="4" t="n"><v>250</v></c>');
    expect(worksheet).toContain('<c r="B4" s="0" t="n"><v>3</v></c>');
    expect(worksheet).toContain("Exported At");
    expect(worksheet).toContain("2026");
    expect(worksheet).toContain('<mergeCell ref="A1:B1"/>');
  });
});
