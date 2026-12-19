function firstAttachment(val) {
  if (!Array.isArray(val) || val.length === 0) return null;
  const item = val[0];
  if (!item || typeof item !== 'object') return null;
  return item;
}

function mapTeableAccountToAuthUser(record, fallbackUser = {}) {
  const fields = (record && record.fields) || {};
  const pic = firstAttachment(fields.profile_pic);
  const resFile = firstAttachment(fields.resume);

  const serverRole = fallbackUser.role;
  const teableRole = typeof fields.role === 'string' ? fields.role : 'candidate';
  const effectiveRole =
    serverRole && serverRole !== 'candidate' ? serverRole : teableRole;

  return {
    id: String(fields.firebase_uid || fallbackUser.uid || ''),
    email: String(fields.email || fallbackUser.email || ''),
    role: effectiveRole,
    fullName: String(fields.full_name || fallbackUser.fullName || 'Voltare Candidate'),
    phone: String(fields.phone || ''),
    collegeId: null,
    collegeName: fields.college_name ? String(fields.college_name) : null,
    collegeVerified: true,
    department: fields.department ? String(fields.department) : null,
    graduationYear:
      typeof fields.graduation_year === 'number'
        ? Math.trunc(fields.graduation_year)
        : null,
    linkedinUrl: fields.linkedin_url ? String(fields.linkedin_url) : null,
    profilePicUrl: pic && pic.presignedUrl ? String(pic.presignedUrl) : null,
    resumeId: resFile && resFile.id ? String(resFile.id) : null,
    resumeName: resFile && resFile.name ? String(resFile.name) : null,
    companyName: null,
    skills: fields.skills ? String(fields.skills) : null,
    hasCompletedVci: Boolean(fields.has_completed_vci),
    isDemoAccount: false,
  };
}

function mapProfilePatchToTeableFields(input) {
  const fields = {};
  if (input.fullName !== undefined) fields.full_name = String(input.fullName).trim();
  if (input.phone !== undefined) fields.phone = String(input.phone).trim();
  if (input.collegeName !== undefined) {
    fields.college_name = input.collegeName ? String(input.collegeName).trim() : null;
  }
  if (input.department !== undefined) {
    fields.department = input.department ? String(input.department).trim() : null;
  }
  if (input.graduationYear !== undefined) {
    fields.graduation_year =
      input.graduationYear === null ? null : Number(input.graduationYear);
  }
  if (input.linkedinUrl !== undefined) {
    fields.linkedin_url = input.linkedinUrl ? String(input.linkedinUrl).trim() : null;
  }
  if (input.skills !== undefined) {
    fields.skills = input.skills ? String(input.skills).trim() : null;
  }
  return fields;
}

module.exports = {
  mapTeableAccountToAuthUser,
  mapProfilePatchToTeableFields,
};
