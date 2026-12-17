const ALLOWED_APPLY_DOMAINS = ['forms.fillout.com', 'voltare.in', 'www.voltare.in'];

function decodeHtmlEntities(text) {
  return text
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;/gi, "'")
    .replace(/&ndash;/gi, '–')
    .replace(/&mdash;/gi, '—');
}

function stripTags(html) {
  return decodeHtmlEntities(html.replace(/<[^>]*>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim();
}

function isHeadingLine(line) {
  if (!line || line.length > 72) return false;
  if (line.startsWith('-') || line.startsWith('•') || line.startsWith('*')) {
    return false;
  }
  const letters = line.replace(/[^A-Za-z]/g, '');
  if (letters.length >= 4 && letters === letters.toUpperCase()) {
    return true;
  }
  return line.endsWith(':') && line.length <= 50;
}

function parseRichTextJd(rawHtml) {
  if (!rawHtml || typeof rawHtml !== 'string') {
    return { summary: '', sections: [] };
  }

  // Split block-level tags (<p>, <li>, <h1-h6>, <div>, <br>) into clean lines
  const normalized = rawHtml
    .replace(/<\s*br\s*\/?\s*>/gi, '\n')
    .replace(/<\/(p|div|li|h[1-6]|tr)>/gi, '\n')
    .replace(/<li[^>]*>/gi, '\n- ');

  const lines = normalized
    .split('\n')
    .map((chunk) => stripTags(chunk))
    .filter(Boolean);

  if (lines.length === 0) {
    return { summary: '', sections: [] };
  }

  const sections = [];
  let currentSection = null;
  const introParagraphs = [];

  for (const line of lines) {
    const isBullet = /^[-•*]\s+/.test(line);
    const cleanBullet = isBullet ? line.replace(/^[-•*]\s+/, '').trim() : line;

    if (!isBullet && isHeadingLine(line)) {
      if (currentSection && currentSection.bullets.length > 0) {
        sections.push(currentSection);
      }
      currentSection = {
        title: line.replace(/:$/, '').trim(),
        bullets: [],
      };
      continue;
    }

    if (currentSection) {
      currentSection.bullets.push(cleanBullet);
    } else {
      introParagraphs.push(cleanBullet);
    }
  }

  if (currentSection && currentSection.bullets.length > 0) {
    sections.push(currentSection);
  }

  let summary = '';
  if (introParagraphs.length > 0) {
    summary = introParagraphs.join('\n\n');
  } else if (sections.length > 0) {
    summary = sections[0].bullets.slice(0, 2).join(' ');
  }

  if (introParagraphs.length > 0 && sections.length === 0) {
    sections.push({
      title: 'Role Overview',
      bullets: introParagraphs,
    });
  }

  return { summary, sections };
}

function extractIsoDate(value) {
  if (!value) return '';
  if (typeof value === 'string') return value;
  if (typeof value === 'object' && typeof value.$date === 'string') {
    return value.$date;
  }
  return '';
}

function isSafeApplyUrl(raw) {
  if (!raw || typeof raw !== 'string') return false;
  const trimmed = raw.trim();
  if (!trimmed) return false;
  try {
    const uri = new URL(trimmed);
    if (uri.protocol !== 'https:' || !uri.hostname) return false;
    const host = uri.hostname.toLowerCase();
    return ALLOWED_APPLY_DOMAINS.some(
      (domain) => host === domain || host.endsWith(`.${domain}`)
    );
  } catch {
    return false;
  }
}

/**
 * Maps a raw Wix CMS `Jobswebsite` item to Flutter's `JobRecord` JSON schema.
 * Never invents missing CMS fields (`companyName`, `compensation`, `experience`, `closingDate`).
 */
function mapWixItemToJobRecord(item) {
  const wixRecordId = String(item._id || '');
  const applyLink = String(item.applyLink || '').trim();
  const { summary, sections } = parseRichTextJd(item.full_jd_display);

  return {
    wixRecordId,
    jobId: String(item.job_id || wixRecordId),
    jobTitle: String(item.job_title || '').trim(),
    companyName: '',
    domain: String(item.domain || '').trim(),
    location: String(item.location || '').trim(),
    jobType: String(item.job_type || '').trim(),
    compensation: '',
    experience: '',
    summary,
    sections,
    applyLink,
    isApplyLinkValid: isSafeApplyUrl(applyLink),
    isOpen: true,
    closingDate: '',
    postedAt: extractIsoDate(item._createdDate),
    source: 'wix_cms',
    createdByUserId: null,
  };
}

module.exports = {
  mapWixItemToJobRecord,
  parseRichTextJd,
  isSafeApplyUrl,
  extractIsoDate,
};
