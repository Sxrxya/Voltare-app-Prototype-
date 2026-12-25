// Compares what a candidate types with the Master Candidate record they already
// own (ownership is always proven by the verified email, never by these values).
// Shapes handled here were measured on the live table: truncated sequences
// ("4521", "99"), Excel scientific notation ("7.17622E+11"), stray punctuation,
// and many spellings of one degree. Nothing in this module writes to Teable:
// roll number and degree are inputs of the permanent Unique ID formula.

const compact = (value) => String(value ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
const SCIENTIFIC = /^\s*(\d(?:\.(\d+))?)E\+?(\d{1,2})\s*$/i;

/** True unless the stored number genuinely identifies a different registration. */
function rollMatches(stored, typed) {
  const known = compact(stored);
  const given = compact(typed);
  if (!known || known === given) return true;
  if (!given) return false;
  const sci = String(stored).match(SCIENTIFIC);
  if (sci) { // Excel dropped the trailing digits: compare the ones that survive.
    if (!/^\d+$/.test(given) || given.length !== Number(sci[3]) + 1) return false;
    const digits = (sci[2] || '').length;
    return Number(given).toExponential(digits) === Number(sci[1]).toFixed(digits) + 'e+' + Number(sci[3]);
  }
  if (/^\d{1,4}$/.test(known)) { // Only the sequence (last four) was recorded.
    const tail = given.slice(-4);
    return given.length >= 4 && (given.endsWith(known) || (/^\d+$/.test(tail) && Number(tail) === Number(known)));
  }
  return false;
}

/** A stored roll number is offered for prefill only when it is complete. */
function completeRoll(stored) {
  const value = String(stored ?? '').trim();
  return compact(value).length > 4 && /\d/.test(value) && !SCIENTIFIC.test(value) ? value : '';
}

const FAMILIES = [
  ['BTK', /^(BTECH|BTK|BACHELOR(S)?(OF|IN)TECH)/], ['MTK', /^(MTECH|MASTER(S)?(OF|IN)TECH)/],
  ['BEN', /^(BEN$|BENG|BACHELOR(S)?(OF|IN)ENG)/], ['MEN', /^(MEN$|MENG|MASTER(S)?(OF|IN)ENG)/],
  ['BSC', /^(BSC|BACHELOR(S)?(OF|IN)SCIENCE)/], ['MSC', /^(MSC|MASTER(S)?(OF|IN)SCIENCE)/],
  ['BCM', /^(BCOM|BCM|BACHELOR(S)?(OF|IN)COMMERCE)/], ['MCM', /^(MCOM|MASTER(S)?(OF|IN)COMMERCE)/],
  ['BBA', /^(BBA|BACHELOR(S)?(OF|IN)BUSINESS)/], ['MBA', /^(MBA|MASTER(S)?(OF|IN)BUSINESS)/],
  ['BCA', /^(BCA|BACHELOR(S)?(OF|IN)COMPUTERAPP)/], ['MCA', /^(MCA|MASTER(S)?(OF|IN)COMPUTERAPP)/],
  ['BARCH', /^(BARCH|BACHELOR(S)?(OF|IN)ARCH)/], ['BAR', /^(BAR$|BACHELOR(S)?(OF|IN)ARTS)/],
  ['MAR', /^MASTER(S)?(OF|IN)ARTS/],
];
// Two-letter degrees need the original separators: "B.E - Mech" is, "BEE" is not.
const SHORT = [['BEN', /^\s*B[.\s]*E\b/i], ['MEN', /^\s*M[.\s]*E\b/i], ['BAR', /^\s*B[.\s]*A\b/i], ['MAR', /^\s*M[.\s]*A\b/i]];

function degreeFamily(value) {
  const text = compact(value);
  if (!text) return null;
  return (FAMILIES.find(([, re]) => re.test(text)) || SHORT.find(([, re]) => re.test(String(value))) || [null])[0];
}

/** B.Tech, B.tech, B-TECH and "Bachelor of Technology (B.Tech)" are one degree. */
function sameDegree(a, b) {
  const left = degreeFamily(a);
  const right = degreeFamily(b);
  return left && right ? left === right : compact(a) === compact(b);
}

module.exports = { rollMatches, completeRoll, degreeFamily, sameDegree };
