const MIME_TYPE = "application/octet-stream";
const MAX_COLUMNS = 16384;
const MAX_ROWS = 1048576;
const crcTable = new Uint32Array(256);

function utf8Encode(text) {
  const bytes = [];
  for (let index = 0; index < text.length; index++) {
    let codePoint = text.codePointAt(index);
    if (codePoint > 0xffff) {
      index++;
    } else if (codePoint >= 0xd800 && codePoint <= 0xdfff) {
      codePoint = 0xfffd;
    }

    if (codePoint <= 0x7f) {
      bytes.push(codePoint);
    } else if (codePoint <= 0x7ff) {
      bytes.push(0xc0 | (codePoint >> 6), 0x80 | (codePoint & 0x3f));
    } else if (codePoint <= 0xffff) {
      bytes.push(
        0xe0 | (codePoint >> 12),
        0x80 | ((codePoint >> 6) & 0x3f),
        0x80 | (codePoint & 0x3f)
      );
    } else {
      bytes.push(
        0xf0 | (codePoint >> 18),
        0x80 | ((codePoint >> 12) & 0x3f),
        0x80 | ((codePoint >> 6) & 0x3f),
        0x80 | (codePoint & 0x3f)
      );
    }
  }
  return new Uint8Array(bytes);
}

for (let index = 0; index < crcTable.length; index++) {
  let value = index;
  for (let bit = 0; bit < 8; bit++) {
    value = value & 1 ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
  }
  crcTable[index] = value >>> 0;
}

function xmlEscape(value) {
  let validXmlText = "";
  for (const character of String(value ?? "")) {
    const codePoint = character.codePointAt(0);
    if (
      codePoint === 0x9 ||
      codePoint === 0xa ||
      codePoint === 0xd ||
      (codePoint >= 0x20 && codePoint <= 0xd7ff) ||
      (codePoint >= 0xe000 && codePoint <= 0xfffd) ||
      (codePoint >= 0x10000 && codePoint <= 0x10ffff)
    ) {
      validXmlText += character;
    }
  }
  return validXmlText
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function columnName(index) {
  let name = "";
  let column = index;
  while (column > 0) {
    const remainder = (column - 1) % 26;
    name = String.fromCharCode(65 + remainder) + name;
    column = Math.floor((column - 1) / 26);
  }
  return name;
}

function cellReference(column, row) {
  return `${columnName(column)}${row}`;
}

function stringCell(reference, value, style = 0) {
  return `<c r="${reference}" s="${style}" t="inlineStr"><is><t xml:space="preserve">${xmlEscape(value)}</t></is></c>`;
}

function numberCell(reference, value, style = 0) {
  const numericValue = Number(value);
  const safeValue = Number.isFinite(numericValue) ? numericValue : 0;
  return `<c r="${reference}" s="${style}" t="n"><v>${safeValue}</v></c>`;
}

function entryStyle(entry) {
  if (
    entry.entryType === "Payment" ||
    (entry.entryType === "Adjustment" &&
      entry.adjustmentDirection === "Decrease")
  ) {
    return 3;
  }
  if (
    entry.entryType === "Credit Sale" ||
    entry.entryType === "Opening Balance" ||
    (entry.entryType === "Adjustment" &&
      entry.adjustmentDirection === "Increase")
  ) {
    return 2;
  }
  return 0;
}

function entryDescription(entry) {
  const currency = new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    minimumFractionDigits: 2
  });
  const type =
    entry.entryType === "Adjustment" && entry.adjustmentDirection
      ? `${entry.entryType} (${entry.adjustmentDirection})`
      : entry.entryType;
  const details = [
    entry.transactionDate,
    type,
    currency.format(Number(entry.amount) || 0),
    entry.description ? `Details: ${entry.description}` : "",
    entry.dueDate ? `Due: ${entry.dueDate}` : "",
    entry.notes ? `Notes: ${entry.notes}` : "",
    entry.adjustmentReason ? `Reason: ${entry.adjustmentReason}` : ""
  ].filter(Boolean);
  return details.join(" | ");
}

const STYLES_XML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;₹&quot;#,##0.00"/></numFmts>
  <fonts count="4">
    <font><sz val="11"/><name val="Calibri"/></font>
    <font><b/><color rgb="FFFFFFFF"/><sz val="11"/><name val="Calibri"/></font>
    <font><b/><color rgb="FFC00000"/><sz val="10"/><name val="Calibri"/></font>
    <font><b/><color rgb="FF008000"/><sz val="10"/><name val="Calibri"/></font>
  </fonts>
  <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF54202B"/><bgColor indexed="64"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left/><right/><top/><bottom style="thin"><color rgb="FFD7BD7A"/></bottom><diagonal/></border>
  </borders>
  <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
  <cellXfs count="7">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"><alignment vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>
    <xf numFmtId="164" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>
    <xf numFmtId="164" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
  <dxfs count="0"/>
  <tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>
</styleSheet>`;

function buildWorksheetXml(customers) {
  const maximumEntries = customers.reduce(
    (maximum, customer) => Math.max(maximum, customer.entries?.length || 0),
    0
  );
  const columnCount = 3 + maximumEntries;
  if (columnCount > MAX_COLUMNS) {
    throw new Error(
      "This report has too many entries for one Excel worksheet."
    );
  }
  if (customers.length + 1 > MAX_ROWS) {
    throw new Error(
      "This report has too many customers for one Excel worksheet."
    );
  }

  const headers = [
    "Customer Name",
    "Phone Number",
    "Due Amount (₹)",
    ...Array.from(
      { length: maximumEntries },
      (_, index) => `Entry ${index + 1}`
    )
  ];
  const rows = [
    `<row r="1" ht="30" customHeight="1">${headers
      .map((header, index) =>
        stringCell(cellReference(index + 1, 1), header, 1)
      )
      .join("")}</row>`
  ];

  customers.forEach((customer, index) => {
    const rowNumber = index + 2;
    const dueAmount = Math.max(0, Number(customer.dueAmount) || 0);
    const cells = [
      stringCell(cellReference(1, rowNumber), customer.name),
      stringCell(cellReference(2, rowNumber), customer.mobile),
      numberCell(
        cellReference(3, rowNumber),
        dueAmount,
        dueAmount > 0 ? 5 : 6
      )
    ];
    (customer.entries || []).forEach((entry, entryIndex) => {
      cells.push(
        stringCell(
          cellReference(entryIndex + 4, rowNumber),
          entryDescription(entry),
          entryStyle(entry)
        )
      );
    });
    rows.push(`<row r="${rowNumber}">${cells.join("")}</row>`);
  });

  const lastColumn = columnName(Math.max(columnCount, 3));
  const lastRow = Math.max(customers.length + 1, 1);
  const entryColumn = columnName(4);
  const autoFilter = customers.length
    ? `<autoFilter ref="A1:${lastColumn}${lastRow}"/>`
    : "";

  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <dimension ref="A1:${lastColumn}${lastRow}"/>
  <sheetViews><sheetView workbookViewId="0"><pane xSplit="3" ySplit="1" topLeftCell="${entryColumn}2" activePane="bottomRight" state="frozen"/><selection pane="bottomRight" activeCell="${entryColumn}2" sqref="${entryColumn}2"/></sheetView></sheetViews>
  <sheetFormatPr defaultRowHeight="30"/>
  <cols>
    <col min="1" max="1" width="26" customWidth="1"/>
    <col min="2" max="2" width="18" customWidth="1"/>
    <col min="3" max="3" width="18" customWidth="1"/>
    ${maximumEntries ? `<col min="4" max="${columnCount}" width="55" customWidth="1"/>` : ""}
  </cols>
  <sheetData>${rows.join("")}</sheetData>
  ${autoFilter}
  <pageMargins left="0.25" right="0.25" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>
</worksheet>`;
}

function formatExportTime(exportedAt) {
  const formattedTime = new Intl.DateTimeFormat("en-IN", {
    dateStyle: "medium",
    timeStyle: "medium"
  }).format(exportedAt);
  const timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  return timeZone ? `${formattedTime} (${timeZone})` : formattedTime;
}

function buildSummaryWorksheetXml(customers, exportedAt) {
  const totalDue = customers.reduce(
    (total, customer) => total + Math.max(0, Number(customer.dueAmount) || 0),
    0
  );
  const exportedTime = formatExportTime(exportedAt);
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <dimension ref="A1:B5"/>
  <sheetViews><sheetView workbookViewId="0"/></sheetViews>
  <sheetFormatPr defaultRowHeight="30"/>
  <cols>
    <col min="1" max="1" width="30" customWidth="1"/>
    <col min="2" max="2" width="42" customWidth="1"/>
  </cols>
  <sheetData>
    <row r="1" ht="32" customHeight="1">${stringCell("A1", "Nyavanandi Wines Customer Report", 1)}${stringCell("B1", "", 1)}</row>
    <row r="3">${stringCell("A3", "Total Due Amount (₹)", 1)}${numberCell("B3", totalDue, 4)}</row>
    <row r="4">${stringCell("A4", "Customers Included", 1)}${numberCell("B4", customers.length)}</row>
    <row r="5">${stringCell("A5", "Exported At", 1)}${stringCell("B5", exportedTime)}</row>
  </sheetData>
  <mergeCells count="1"><mergeCell ref="A1:B1"/></mergeCells>
  <pageMargins left="0.5" right="0.5" top="0.5" bottom="0.5" header="0.2" footer="0.2"/>
</worksheet>`;
}

function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc = crcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function write16(view, offset, value) {
  view.setUint16(offset, value, true);
}

function write32(view, offset, value) {
  view.setUint32(offset, value, true);
}

function createZip(files) {
  const localRecords = [];
  const centralRecords = [];
  let localOffset = 0;
  let centralSize = 0;

  files.forEach(({ name, content }) => {
    const filename = utf8Encode(name);
    const data = utf8Encode(content);
    const checksum = crc32(data);
    const localRecord = new Uint8Array(30 + filename.length + data.length);
    const localView = new DataView(localRecord.buffer);
    write32(localView, 0, 0x04034b50);
    write16(localView, 4, 20);
    write16(localView, 6, 0x0800);
    write16(localView, 8, 0);
    write16(localView, 12, 0x0021);
    write32(localView, 14, checksum);
    write32(localView, 18, data.length);
    write32(localView, 22, data.length);
    write16(localView, 26, filename.length);
    write16(localView, 28, 0);
    localRecord.set(filename, 30);
    localRecord.set(data, 30 + filename.length);
    localRecords.push(localRecord);

    const centralRecord = new Uint8Array(46 + filename.length);
    const centralView = new DataView(centralRecord.buffer);
    write32(centralView, 0, 0x02014b50);
    write16(centralView, 4, 20);
    write16(centralView, 6, 20);
    write16(centralView, 8, 0x0800);
    write16(centralView, 10, 0);
    write16(centralView, 14, 0x0021);
    write32(centralView, 16, checksum);
    write32(centralView, 20, data.length);
    write32(centralView, 24, data.length);
    write16(centralView, 28, filename.length);
    write16(centralView, 30, 0);
    write16(centralView, 32, 0);
    write16(centralView, 34, 0);
    write16(centralView, 36, 0);
    write32(centralView, 38, 0);
    write32(centralView, 42, localOffset);
    centralRecord.set(filename, 46);
    centralRecords.push(centralRecord);
    localOffset += localRecord.length;
    centralSize += centralRecord.length;
  });

  const archive = new Uint8Array(localOffset + centralSize + 22);
  let offset = 0;
  localRecords.forEach((record) => {
    archive.set(record, offset);
    offset += record.length;
  });
  const centralOffset = offset;
  centralRecords.forEach((record) => {
    archive.set(record, offset);
    offset += record.length;
  });

  const endRecord = new DataView(archive.buffer, offset, 22);
  write32(endRecord, 0, 0x06054b50);
  write16(endRecord, 4, 0);
  write16(endRecord, 6, 0);
  write16(endRecord, 8, files.length);
  write16(endRecord, 10, files.length);
  write32(endRecord, 12, centralSize);
  write32(endRecord, 16, centralOffset);
  write16(endRecord, 20, 0);
  return archive;
}

export { buildSummaryWorksheetXml, buildWorksheetXml };

export function createCustomerReportXlsx(customers, exportedAt = new Date()) {
  const summaryWorksheetXml = buildSummaryWorksheetXml(customers, exportedAt);
  const worksheetXml = buildWorksheetXml(customers);
  const files = [
    {
      name: "[Content_Types].xml",
      content: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>`
    },
    {
      name: "_rels/.rels",
      content: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`
    },
    {
      name: "xl/workbook.xml",
      content: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="Summary" sheetId="1" r:id="rId1"/><sheet name="Customer Report" sheetId="2" r:id="rId2"/></sheets>
</workbook>`
    },
    {
      name: "xl/_rels/workbook.xml.rels",
      content: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
  <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`
    },
    {
      name: "xl/worksheets/sheet1.xml",
      content: summaryWorksheetXml
    },
    {
      name: "xl/worksheets/sheet2.xml",
      content: worksheetXml
    },
    { name: "xl/styles.xml", content: STYLES_XML },
  ];
  return new Blob([createZip(files)], { type: MIME_TYPE });
}
