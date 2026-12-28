const columns = [
  ['Name', 'fullName'], ['Email', 'email'], ['Role', 'role'], ['Account status', 'status'], ['Email verified', 'emailVerified'],
  ['Phone', 'phone'], ['Candidate ID', 'candidateUniqueId'], ['College', 'collegeName'], ['College approval', 'collegeApprovalStatus'],
  ['Department', 'department'], ['Graduation year', 'graduationYear'], ['Designation', 'designation'], ['City', 'city'], ['State', 'state'],
  ['Sign-in methods', 'providers'], ['Registered', 'createdAt'],
];

// Spreadsheet apps run a cell that starts with one of these as a formula.
function cell(value) {
  let text = value == null ? '' : Array.isArray(value) ? value.join(' ') : value === true ? 'Yes' : value === false ? 'No' : String(value);
  if (/^\s*[=+@\-\t\r]/.test(text)) text = `'${text}`;
  return /[",\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

/** CSV with a byte-order mark, so Excel reads names in any script correctly. */
function usersCsv(users) {
  return '\uFEFF' + [columns.map(([title]) => title), ...users.map((user) => columns.map(([, key]) => user[key]))]
    .map((row) => row.map(cell).join(',')).join('\r\n') + '\r\n';
}

module.exports = { usersCsv };
