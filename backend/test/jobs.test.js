const test = require('node:test');
const assert = require('node:assert/strict');
const {
  mapWixItemToJobRecord,
  mapJobRecordToWixFields,
  parseRichTextJd,
} = require('../src/services/jobMapper');
const { createApp } = require('../src/server');

test('parseRichTextJd preserves headings and bullets from Wix HTML', () => {
  const html = `
    <p class="font_7">ABOUT THE ROLE</p>
    <p class="font_7"><br></p>
    <p class="font_7">- Support business growth in Steel Construction.</p>
    <p class="font_7">- Coordinate with client teams.</p>
    <p class="font_7">REQUIREMENTS</p>
    <p class="font_7">- Strong communication skills.</p>
  `;
  const parsed = parseRichTextJd(html);
  assert.equal(parsed.sections.length, 2);
  assert.equal(parsed.sections[0].title, 'ABOUT THE ROLE');
  assert.equal(parsed.sections[0].bullets.length, 2);
  assert.equal(parsed.sections[1].title, 'REQUIREMENTS');
  assert.equal(parsed.sections[1].bullets[0], 'Strong communication skills.');
  assert.ok(parsed.summary.includes('Steel Construction'));
});

test('mapWixItemToJobRecord maps verified fields and leaves missing fields empty', () => {
  const sample = {
    _id: 'd8c4d751-98b9-4094-a681-4b6b09a38a61',
    job_id: '2026_BD_0007',
    job_title: 'Business Development Specialist (Civil)',
    location: 'Chennai',
    domain: 'Business Development',
    job_type: '3-month internship followed by Full-Time Employment',
    applyLink: 'https://forms.fillout.com/t/1cNHfZinYuus',
    full_jd_display: '<p>ABOUT THE ROLE</p><p>- Lead client outreach.</p>',
    _createdDate: { $date: '2026-11-17T16:35:35.895Z' },
  };
  const mapped = mapWixItemToJobRecord(sample);
  assert.equal(mapped.wixRecordId, sample._id);
  assert.equal(mapped.jobId, '2026_BD_0007');
  assert.equal(mapped.companyName, '');
  assert.equal(mapped.compensation, '');
  assert.equal(mapped.experience, '');
  assert.equal(mapped.closingDate, '');
  assert.equal(mapped.isOpen, true);
  assert.equal(mapped.isApplyLinkValid, true);
  assert.equal(mapped.postedAt, '2026-11-17T16:35:35.895Z');
  assert.equal(mapped.source, 'wix_cms');
});

test('Express app enforces Firebase auth on /api/jobs and exposes /health', async () => {
  const app = createApp();
  const server = app.listen(0);
  const { port } = server.address();
  try {
    const healthRes = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(healthRes.status, 200);
    const healthJson = await healthRes.json();
    assert.equal(healthJson.status, 'ok');
    assert.equal(healthJson.mode, 'read_write');

    const unauthRes = await fetch(`http://127.0.0.1:${port}/api/jobs`);
    assert.equal(unauthRes.status, 401);

    const writeRes = await fetch(`http://127.0.0.1:${port}/api/admin/jobs`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{}',
    });
    assert.equal(writeRes.status, 401);
  } finally {
    server.close();
  }
});

test('mapJobRecordToWixFields preserves system fields and formats rich text JD', () => {
  const wixFields = mapJobRecordToWixFields(
    {
      jobId: 'VOL_2026_9999',
      jobTitle: 'Backend Engineer',
      location: 'Bengaluru',
      domain: 'Engineering',
      jobType: 'Full-time',
      summary: 'Build scalable APIs.',
      sections: [{ title: 'Responsibilities', bullets: ['Design REST services'] }],
      applyLink: 'https://forms.fillout.com/t/example',
    },
    {
      _id: 'old-id',
      _slug: 'old-slug',
      _pageLink_711mv4f: '/jobs/old-slug',
    }
  );
  assert.equal(wixFields._id, undefined);
  assert.equal(wixFields._slug, undefined);
  assert.equal(wixFields._pageLink_711mv4f, undefined);
  assert.equal(wixFields.job_title, 'Backend Engineer');
  assert.equal(parseRichTextJd(wixFields.full_jd_display).sections[0].title,'Responsibilities');
  assert.ok(wixFields.full_jd_display.includes('- Design REST services'));
});
