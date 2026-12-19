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

const PERSONAL_EMAIL_MESSAGE =
  'College registration requires an official organisation email address. Personal email addresses cannot be used.';

const DOMAIN_NOT_ALLOWED_MESSAGE =
  'College registration is restricted to verified organisation email domains. This domain is not currently allowlisted.';

const INVALID_EMAIL_MESSAGE =
  'Enter a valid official organisation email address.';

const EMAIL_NOT_VERIFIED_MESSAGE =
  'Please verify your official organisation email address before completing college registration.';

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

function normalizeAllowedDomains(domains) {
  if (!Array.isArray(domains)) return [];
  return domains
    .map((entry) => String(entry || '').trim().toLowerCase().replace(/^\.+|\.+$/g, ''))
    .filter((entry) => entry && !isPersonalEmailDomain(entry));
}

function validateCollegeEmail(rawEmail, allowedDomains = []) {
  const email = normalizeEmail(rawEmail);
  const domain = extractEmailDomain(email);

  if (!domain) {
    return {
      allowed: false,
      code: 'INVALID_COLLEGE_EMAIL',
      message: INVALID_EMAIL_MESSAGE,
      domain: null,
    };
  }

  if (isPersonalEmailDomain(domain)) {
    return {
      allowed: false,
      code: 'PERSONAL_EMAIL_NOT_ALLOWED',
      message: PERSONAL_EMAIL_MESSAGE,
      domain,
    };
  }

  const normalizedAllowlist = normalizeAllowedDomains(allowedDomains);
  if (normalizedAllowlist.length === 0) {
    return {
      allowed: false,
      code: 'COLLEGE_DOMAIN_NOT_ALLOWLISTED',
      message: DOMAIN_NOT_ALLOWED_MESSAGE,
      domain,
    };
  }

  const matched = normalizedAllowlist.some(
    (entry) => domain === entry || domain.endsWith(`.${entry}`)
  );

  if (!matched) {
    return {
      allowed: false,
      code: 'COLLEGE_DOMAIN_NOT_ALLOWLISTED',
      message: DOMAIN_NOT_ALLOWED_MESSAGE,
      domain,
    };
  }

  return {
    allowed: true,
    code: null,
    message: null,
    domain,
  };
}

module.exports = {
  PERSONAL_EMAIL_DOMAINS,
  PERSONAL_EMAIL_MESSAGE,
  DOMAIN_NOT_ALLOWED_MESSAGE,
  INVALID_EMAIL_MESSAGE,
  EMAIL_NOT_VERIFIED_MESSAGE,
  extractEmailDomain,
  isPersonalEmailDomain,
  normalizeAllowedDomains,
  validateCollegeEmail,
};
