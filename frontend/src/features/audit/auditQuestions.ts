/** Blank question lists for the audit screens. The answers are kept in the database, one set for each audit. */
export const CHECKLIST: Record<string, string[]> = {
  'General': [
    'Are the books of account maintained as per prescribed format?',
    'Is the accounting software used compliant and auditable?',
    'Are all bank accounts reconciled monthly?',
  ],
  'Revenue': [
    'Is the nature of business and revenue streams identified?',
    'Is revenue recognised in accordance with the applicable standard (Ind AS 115/AS 9)?',
    'Are contracts, POs, work orders, and performance obligations documented?',
    'Is cut-off at period end properly checked, including unbilled revenue?',
    'Is revenue reconciled with GST returns / sales registers?',
    'Are disclosures on accounting policy, disaggregation, and significant judgements adequate?',
  ],
  'Expenses': [
    'Are major expense heads analytically reviewed?',
    'Are capital vs revenue expenditure classifications appropriate?',
    'Are provisions made for all known liabilities?',
    'Is depreciation computed as per applicable rates?',
  ],
  'GST Compliance': [
    'Is ITC availed matching GSTR-2B/2A?',
    'Are outward supplies reconciled with books?',
    'Are RCM liabilities identified and paid?',
    'Are GST returns filed on time?',
  ],
  'TDS Compliance': [
    'Are all applicable TDS sections covered?',
    'Is TDS deducted and deposited timely?',
    'Are TDS certificates issued?',
    'Are TDS returns filed?',
  ],
}

/** Answered in words, by the client. */
export const QUESTIONNAIRES: Record<string, string[]> = {
  'Management': [
    'Have there been any significant changes in the business during the year?',
    'Are there any pending litigation or contingent liabilities?',
    'Has management identified any fraud or suspected fraud?',
    'Were there any significant accounting estimates revised during the year?',
  ],
  'Internal Control': [
    'Is there a documented delegation of authority matrix?',
    'Are bank reconciliations performed and reviewed monthly?',
    'Is inventory physically verified at year-end?',
  ],
  'Compliance': [
    'Have all statutory dues been deposited on time?',
    'Is the register of contracts with related parties maintained?',
  ],
  'Representation Letter': [
    'Management acknowledges responsibility for fair presentation of financial statements',
    'All material transactions have been recorded',
  ],
}

export const TAX_FORMS: Record<string, { about: string; questions: string[] }> = {
  'Form 3CA': { about: 'Audit report u/s 44AB — accounts audited under other law', questions: [
    'Is the entity required to get accounts audited under any law other than Income Tax Act?',
    'Has the audit been conducted and signed by a qualified CA?',
    'Does the report comply with the format prescribed under Rule 6G?',
    'Is Form 3CD attached along with Form 3CA?',
    'Are all disclosures complete and accurate?',
  ] },
  'Form 3CB': { about: 'Audit report u/s 44AB — accounts not audited under other law', questions: [
    'Is the entity NOT required to get accounts audited under any other law?',
    'Has the CA conducted independent audit procedures?',
    'Are financial statements prepared as per applicable accounting standards?',
    'Is the audit conducted for the full period of the previous year?',
    'Are all significant accounting policies disclosed?',
  ] },
  'Form 3CE': { about: 'Audit report u/s 44DA (royalties/fees from foreign companies)', questions: [
    'Is the assessee a non-resident receiving royalties/fees for technical services?',
    'Is the income taxable under section 44DA?',
    'Are the agreements/contracts documented?',
    'Has the income been correctly computed as per applicable provisions?',
  ] },
}

export const PLANNING = [
    'Engagement letter signed',
    'Independence check completed',
    'Prior year audit files reviewed',
    'Audit scope document finalised',
    'Materiality computed',
    'Team briefing meeting held',
    'Client PBC list shared',
  ]

export const REVIEW = [
    'All working papers reviewed and signed off',
    'All observations raised and responses received',
    'CARO checklist complete',
    'Materiality assessment finalised',
    'Subsequent events review completed',
    'Going concern assessment done',
    'Draft financial statements reviewed',
    'Management letter drafted',
  ]
