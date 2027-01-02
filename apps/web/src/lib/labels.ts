export const STATUS_AR: Record<string, string> = {
  DRAFT: 'مسودة',
  BOOKED: 'محجوزة',
  RECEIVED: 'مستلمة',
  DEPARTED: 'غادرت',
  ARRIVED: 'وصلت',
  CLEARED: 'مخلّصة',
  DELIVERED: 'مسلّمة',
  OPS_CLOSED: 'اكتملت العمليات',
  INVOICED: 'مفوترة',
  CLOSED: 'مغلقة',
  CANCELLED: 'ملغاة',
  OPEN: 'مفتوحة',
  IN_PROGRESS: 'قيد التنفيذ',
  WAITING: 'بانتظار',
  DONE: 'منجزة',
  WAITING_STAFF: 'بانتظار الموظف',
  WAITING_CUSTOMER: 'بانتظار العميل',
  REQUESTED: 'بانتظار العروض',
  ANSWERED: 'تم الاختيار',
  LAPSED: 'انتهت',
  PROMOTED: 'تحولت لسعر',
  PENDING: 'قيد الإرسال',
  SENT: 'أُرسل',
  FAILED: 'فشل',
  RESPONDED: 'رد',
  NO_RESPONSE: 'لم يرد',
  QUEUED: 'في الطابور',
  DELIVERED_MSG: 'وصلت',
  READ: 'قُرئت',
  ACTIVE: 'نشط',
  PROSPECT: 'محتمل',
};
export const INTENT_AR: Record<string, string> = {
  SHIPMENT_STATUS: 'حالة شحنة',
  INVOICE: 'فواتير',
  QUOTE_REQUEST: 'طلب سعر',
  QUOTE_STATUS: 'متابعة عرض',
  BOOKING_REQUEST: 'حجز',
  COMPLAINT: 'شكوى',
  DOCUMENTS: 'مستندات',
  HUMAN: 'يطلب موظف',
  GREETING: 'تحية',
  SUPPLIER_QUOTE: 'عرض مورد',
  OTHER: 'أخرى',
};
export const MODE_AR: Record<string, string> = {
  AIR: 'جوي',
  OCEAN: 'بحري',
  ROAD: 'بري',
  CUSTOMS: 'تخليص',
  WAREHOUSE: 'تخزين',
};
export const PRIORITY_AR: Record<string, string> = { CRITICAL: 'حرجة', HIGH: 'عالية', NORMAL: 'عادية', LOW: 'منخفضة' };
export const fmtDate = (d?: string | null) =>
  d
    ? new Date(d).toLocaleString('ar-SA-u-nu-latn', {
        dateStyle: 'medium',
        timeStyle: 'short',
        timeZone: 'Asia/Riyadh',
      })
    : '—';
export const fmtDay = (d?: string | null) =>
  d ? new Date(d).toLocaleDateString('ar-SA-u-nu-latn', { dateStyle: 'medium', timeZone: 'Asia/Riyadh' }) : '—';

export const APPROVAL_AR: Record<string, string> = {
  PENDING: 'بانتظار الموافقة',
  APPROVED: 'موافَق عليه',
  REJECTED: 'مرفوض',
  RETURNED: 'مُعاد للتعديل',
  SUPERSEDED: 'استُبدل بطلب أحدث',
  CANCELLED: 'مسحوب',
};
export const DECISION_AR: Record<string, string> = { APPROVED: 'وافق', REJECTED: 'رفض', RETURNED: 'رجّعه للتعديل' };
export const APPROVAL_TYPE_AR: Record<string, string> = { AF_JOB_CANCEL: 'إلغاء شحنة جوية بعد الحجز' };
export const DOC_CLASS_AR: Record<string, string> = {
  SHIPMENT: 'مستند شحن',
  ACCOUNTING_TAX: 'محاسبي / ضريبي',
  CONTRACT: 'عقد',
  CORRESPONDENCE: 'مراسلات',
  LICENCE: 'ترخيص',
  PERSONNEL: 'موظفين',
  WORKING: 'مسودة عمل',
};
export const fmtSize = (b?: number | string | null) => {
  const n = Number(b ?? 0);
  return n > 1048576 ? `${(n / 1048576).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1024))} KB`;
};

export const ROLE_AR: Record<string, string> = {
  ADM: 'مدير النظام',
  OPS: 'منسق عمليات',
  OPM: 'مدير العمليات',
  AFM: 'مدير الشحن الجوي',
  OFM: 'مدير الشحن البحري',
  RFM: 'مدير النقل البري',
  DRV: 'سائق',
  CUS: 'مخلّص جمركي',
  CMG: 'المدير التجاري',
  CCO: 'مسؤول الالتزام',
  FMG: 'المدير المالي',
  CFO: 'الرئيس التنفيذي للمالية',
  BCL: 'موظف فوترة',
  BMG: 'مدير الفوترة',
  SMG: 'مدير المبيعات',
  SEX: 'مندوب مبيعات',
  PRA: 'محلل تسعير',
  PRM: 'مدير التسعير',
  PMG: 'مدير المشتريات',
  CST: 'خدمة العملاء',
  CXM: 'مدير تجربة العملاء',
  DCT: 'مسؤول الوثائق',
  EMP: 'موظف',
  DPO: 'مسؤول حماية البيانات',
  ENG: 'مهندس التكامل',
  SEC: 'مسؤول أمن المعلومات',
  TEC: 'الدعم الفني',
};
