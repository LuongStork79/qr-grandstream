// Private-sheet ingestion. This web app exposes no read endpoint.
const TAB = 'CLG_ThietBi';
const HEAD = ['DuAn', 'MAC', 'Serial', 'PWD', 'GioQuetUTC'];
const TOKEN_PATTERN = /^[A-Za-z0-9_-]{43}$/;
function result_(body) {
  return ContentService.createTextOutput(JSON.stringify(body)).setMimeType(ContentService.MimeType.JSON);
}

function matches_(actual, expected) {
  if (typeof actual !== 'string' || !TOKEN_PATTERN.test(actual) || !TOKEN_PATTERN.test(expected || '')) return false;
  const a = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, actual, Utilities.Charset.UTF_8);
  const b = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, expected, Utilities.Charset.UTF_8);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

function normalizeRow_(row) {
  if (!row || typeof row !== 'object' || Array.isArray(row)) return null;
  if (typeof row.project !== 'string') return null;
  const project = row.project.trim().normalize('NFC');
  if (!/^[\p{L}\p{N}][\p{L}\p{M}\p{N} ._()\/&-]{0,79}$/u.test(project)) return null;
  if (typeof row.mac !== 'string' || !/^(?:[A-F0-9]{2}:){5}[A-F0-9]{2}$/.test(row.mac) ||
      row.mac === 'FF:FF:FF:FF:FF:FF' || row.mac === '00:00:00:00:00:00') return null;
  if (typeof row.serial !== 'string' || !/^[A-Z0-9][A-Z0-9-]{3,24}$/.test(row.serial)) return null;
  if (typeof row.scannedAt !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(row.scannedAt) ||
      !Number.isFinite(Date.parse(row.scannedAt))) return null;
  const pwd = row.pwd == null ? '' : row.pwd;
  if (typeof pwd !== 'string' || pwd.length > 128 || /[\x00-\x1f\x7f-\x9f]/.test(pwd)) return null;
  return [project, row.mac, row.serial, pwd, row.scannedAt];
}

function doPost(e) {
  const body = e && e.postData && e.postData.contents;
  if (typeof body !== 'string' || body.length > 4096) return result_({ok:false, code:'INVALID'});
  let input;
  try { input = JSON.parse(body); } catch (_) { return result_({ok:false, code:'INVALID'}); }
  if (!input || typeof input !== 'object' || Array.isArray(input)) return result_({ok:false, code:'INVALID'});
  const props = PropertiesService.getScriptProperties();
  if (!matches_(input.token, props.getProperty('SYNC_TOKEN'))) return result_({ok:false, code:'UNAUTHORIZED'});
  const id = props.getProperty('SHEET_ID');
  if (!id || props.getProperty('ALLOW_READABLE_PWD') !== 'YES') return result_({ok:false, code:'SETUP'});
  // Fail closed if the owner hasn't enabled the Sheets service used for exact RAW writes.
  if (typeof Sheets === 'undefined') return result_({ok:false, code:'SETUP'});
  if (input.row == null) {
    try {
      const book = SpreadsheetApp.openById(id);
      const existing = book.getSheetByName(TAB);
      if (existing && existing.getLastRow() > 0 && !headersOK_(existing)) return result_({ok:false, code:'SCHEMA'});
      return result_({ok:true});
    } catch (_) { return result_({ok:false, code:'SETUP'}); }
  }
  const row = normalizeRow_(input.row);
  if (!row) return result_({ok:false, code:'INVALID'});
  const lock = LockService.getScriptLock();
  if (!lock.tryLock(7000)) return result_({ok:false, code:'BUSY'});
  try {
    const book = SpreadsheetApp.openById(id);
    let sheet = book.getSheetByName(TAB);
    if (!sheet) { sheet = book.insertSheet(TAB); SpreadsheetApp.flush(); }
    if (!sheet.getLastRow()) {
      Sheets.Spreadsheets.Values.update({values:[HEAD]}, id, TAB + '!A1:E1', {valueInputOption:'RAW'});
      sheet.setFrozenRows(1);
      SpreadsheetApp.flush();
    }
    if (!headersOK_(sheet)) return result_({ok:false, code:'SCHEMA'});
    const last = sheet.getLastRow();
    if (last > 1) {
      const keys = sheet.getRange(2, 1, last - 1, 2).getDisplayValues();
      const wanted = row[0].toLowerCase();
      const index = keys.findIndex(v => v[0].normalize('NFC').toLowerCase() === wanted && v[1] === row[1]);
      if (index >= 0) {
        const saved = sheet.getRange(index + 2, 3, 1, 2).getDisplayValues()[0];
        if (saved[0] === row[2] && saved[1] === row[3]) return result_({ok:true, duplicate:true});
        return result_({ok:false, code:'DUPLICATE'});
      }
    }
    // RAW prevents formula interpretation and retains leading zeroes, exact case and punctuation.
    Sheets.Spreadsheets.Values.append({values:[row]}, id, TAB + '!A:E',
      {valueInputOption:'RAW', insertDataOption:'INSERT_ROWS'});
    return result_({ok:true});
  } catch (_) {
    return result_({ok:false, code:'WRITE_FAILED'});
  } finally {
    lock.releaseLock();
  }
}
function headersOK_(sheet) {
  return sheet.getRange(1, 1, 1, HEAD.length).getDisplayValues()[0].every((value, i) => value === HEAD[i]);
}
