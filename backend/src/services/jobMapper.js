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
    .replace(/<li\b[^>]*>/gi, '\n- ')
    .replace(/<(?:strong|b|h[1-6])\b[^>]*>([^<>]{2,80})<\/(?:strong|b|h[1-6])>\s*(?=\n|$)/gi, (_, label) => label.trim().replace(/:$/, '') + ':');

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

  return { summary, sections, intro: introParagraphs.join('\n\n') };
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
  const { summary, sections, intro } = parseRichTextJd(item.full_jd_display);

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
    summary: intro ?? summary,
    sections: sections.map(section=>({...section,heading:section.title})),
    applyLink,
    isApplyLinkValid: isSafeApplyUrl(applyLink),
    isOpen: true,
    closingDate: '',
    postedAt: extractIsoDate(item._createdDate),
    source: 'wix_cms',
    createdByUserId: null,
  };
}

function escapeHtml(text) {
  return String(text || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function buildRichTextJdHtml({ summary = '', sections = [] }) {
  const blocks = [];
  const trimmedSummary = String(summary || '').trim();
  if (trimmedSummary) {
    for (const para of trimmedSummary.split(/\n{2,}/)) {
      const clean = para.trim();
      if (clean) blocks.push(`<p class="font_7">${escapeHtml(clean)}</p>`);
    }
  }
  for (const sec of sections || []) {
    const title = String(sec.title || '').trim();
    const bullets = Array.isArray(sec.bullets) ? sec.bullets : [];
    if (title) {
      blocks.push('<p class="font_7"><br></p>');
      blocks.push(`<p class="font_7"><strong>${escapeHtml(title)}:</strong></p>`);
    }
    for (const b of bullets) {
      const clean = String(b || '').trim();
      if (clean) blocks.push(`<p class="font_7">- ${escapeHtml(clean)}</p>`);
    }
  }
  return blocks.join('\n');
}

function mapJobRecordToWixFields(input, existing = null) {
  const merged = { ...(existing || {}) };
  if (input.jobId !== undefined) merged.job_id = String(input.jobId).trim();
  if (input.jobTitle !== undefined) merged.job_title = String(input.jobTitle).trim();
  if (input.location !== undefined) merged.location = String(input.location).trim();
  if (input.domain !== undefined) merged.domain = String(input.domain).trim();
  if (input.jobType !== undefined) merged.job_type = String(input.jobType).trim();
  if (input.applyLink !== undefined) merged.applyLink = String(input.applyLink).trim();

  if (input.summary !== undefined || input.sections !== undefined) {
    merged.full_jd_display = buildRichTextJdHtml({
      summary: input.summary ?? '',
      sections: input.sections ?? [],
    });
  }

  // Never overwrite Wix system/page fields during updates
  delete merged._id;
  delete merged._createdDate;
  delete merged._updatedDate;
  delete merged._owner;
  delete merged._slug;
  delete merged._pageLink_711mv4f;
  return merged;
}

module.exports = {
  mapWixItemToJobRecord,
  mapJobRecordToWixFields,
  buildRichTextJdHtml,
  parseRichTextJd,
  isSafeApplyUrl,
  extractIsoDate,
};
