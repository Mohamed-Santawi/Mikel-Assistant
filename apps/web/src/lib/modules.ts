/** Phase 0 and 1 modules from the FRD package, in build order (docs/roadmap.md). */
export const MODULES = [
  { code: 'M31', ar: 'سير العمل والأتمتة', en: 'Workflow and Automation', phase: 0 },
  { code: 'M30', ar: 'الوثائق والمراسلات', en: 'Documents and Correspondence', phase: 0 },
  { code: 'M35', ar: 'بوابة التكامل', en: 'API Integration Gateway', phase: 0 },
  { code: 'M23', ar: 'المبيعات وإدارة العملاء', en: 'Sales and CRM', phase: 1 },
  { code: 'M24', ar: 'التسعير والأسعار', en: 'Pricing and Rates', phase: 1 },
  { code: 'M22', ar: 'الائتمان والتحصيل', en: 'Credit and Collection', phase: 1 },
  { code: 'M25', ar: 'المشتريات', en: 'Procurement', phase: 1 },
  { code: 'M01', ar: 'الشحن الجوي', en: 'Air Freight', phase: 1 },
  { code: 'M02', ar: 'الشحن البحري', en: 'Ocean Freight', phase: 1 },
  { code: 'M03', ar: 'الشحن البري', en: 'Road Freight', phase: 1 },
  { code: 'M06', ar: 'التخليص الجمركي', en: 'Customs Clearance', phase: 1 },
  { code: 'M07', ar: 'الامتثال التجاري', en: 'Trade Compliance', phase: 1 },
  { code: 'M20', ar: 'الفوترة', en: 'Billing and Invoicing', phase: 1 },
  { code: 'M19', ar: 'المالية والمحاسبة', en: 'Finance and Accounting', phase: 1 },
  { code: 'M21', ar: 'التكلفة والربحية', en: 'Cost and Profitability', phase: 1 },
  { code: 'M27', ar: 'بوابة العملاء', en: 'Customer Portal', phase: 1 },
] as const;
