const PERSONAL_EMAIL_DOMAINS = new Set([
  'gmail.com',
  'googlemail.com',
  'yahoo.com',
  'yahoo.co.in',
  'yahoo.co.uk',
  'yahoo.in',
  'ymail.com',
  'rocketmail.com',
  'outlook.com',
  'outlook.in',
  'hotmail.com',
  'hotmail.co.in',
  'hotmail.co.uk',
  'live.com',
  'live.in',
  'msn.com',
  'icloud.com',
  'me.com',
  'mac.com',
  'aol.com',
  'proton.me',
  'protonmail.com',
  'pm.me',
  'zoho.com',
  'zohomail.com',
  'zohomail.in',
  'yandex.com',
  'yandex.ru',
  'mail.com',
  'gmx.com',
  'gmx.net',
  'rediffmail.com',
  'fastmail.com',
  'tutanota.com',
  'tuta.io',
  'hey.com',
]);

const INVALID_EMAIL_MESSAGE = 'Enter a valid email address.';

function normalizeEmail(rawEmail) {
  return String(rawEmail || '').trim().toLowerCase();
}

function extractEmailDomain(rawEmail) {
  const email = normalizeEmail(rawEmail);
  const parts = email.split('@');
  if (parts.length !== 2) return null;
  const [local, domain] = parts;
  if (!local || !domain || /\s/.test(email)) return null;
  if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/.test(domain)) {
    return null;
  }
  return domain;
}

function isPersonalEmailDomain(domain) {
  const normalized = String(domain || '').trim().toLowerCase();
  if (!normalized) return false;
  if (PERSONAL_EMAIL_DOMAINS.has(normalized)) return true;
  for (const provider of PERSONAL_EMAIL_DOMAINS) {
    if (normalized.endsWith(`.${provider}`)) return true;
  }
  return false;
}

/**
 * A college may register with an institutional or a personal address, so only
 * the format is checked here. The address never decides approval: a Super Admin
 * verifies every institution.
 */
function validateCollegeEmail(rawEmail) {
  const domain = extractEmailDomain(rawEmail);
  return domain
    ? { allowed: true, code: null, message: null, domain }
    : { allowed: false, code: 'INVALID_COLLEGE_EMAIL', message: INVALID_EMAIL_MESSAGE, domain: null };
}

/** A hint for the reviewing administrator: 'personal', 'academic' or 'other'. */
function emailDomainType(rawEmail, academicDomains = []) {
  const domain = extractEmailDomain(rawEmail);
  if (!domain) return 'other';
  if (isPersonalEmailDomain(domain)) return 'personal';
  return academicDomains.some((entry) => domain === entry || domain.endsWith(`.${entry}`))
    ? 'academic'
    : 'other';
}

module.exports = {
  PERSONAL_EMAIL_DOMAINS,
  INVALID_EMAIL_MESSAGE,
  extractEmailDomain,
  isPersonalEmailDomain,
  validateCollegeEmail,
  emailDomainType,
};
