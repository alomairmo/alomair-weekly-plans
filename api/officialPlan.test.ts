import { readFileSync } from 'node:fs'
import path from 'node:path'
import { describe, expect, it } from 'vitest'
import { educationAdministrationLabel, officialSchoolName, stageSuffix } from '../src/lib/officialPlan'

const root = path.resolve(import.meta.dirname, '..')
const printable = readFileSync(path.join(root, 'src/components/PrintablePlan.tsx'), 'utf8')
const setup = readFileSync(path.join(root, 'src/components/SchoolSetup.tsx'), 'utf8')
const exporter = readFileSync(path.join(root, 'src/lib/schoolPlanExport.ts'), 'utf8')

describe('اسم المدرسة الرسمي', () => {
  it('يشتق المرحلة بعد التطبيع NFKC دون تكرارها', () => {
    expect(stageSuffix('المرحلة الابتدائية')).toBe('الابتدائية')
    expect(stageSuffix('متوسطة')).toBe('المتوسطة')
    expect(stageSuffix('الثانوية')).toBe('الثانوية')
    expect(officialSchoolName('مدرسة العماير', ['ابتدائية'])).toBe('مدرسة العماير الابتدائية')
    expect(officialSchoolName('مدرسة العماير الابتدائية', ['الابتدائية'])).toBe('مدرسة العماير الابتدائية')
    expect(officialSchoolName('مدرسة العماير المتوسطة', ['ثانوية'])).toBe('مدرسة العماير الثانوية')
  })

  it('يدعم خطة معلم تجمع أكثر من مرحلة', () => {
    expect(officialSchoolName('مدرسة العماير', ['ابتدائية', 'متوسطة'])).toBe('مدرسة العماير الابتدائية والمتوسطة')
  })

  it('يضيف صيغة إدارة التعليم مرة واحدة فقط', () => {
    expect(educationAdministrationLabel('الرياض')).toBe('إدارة تعليم الرياض')
    expect(educationAdministrationLabel('إدارة تعليم الرياض')).toBe('إدارة تعليم الرياض')
    expect(educationAdministrationLabel(null)).toBe('')
  })
})

describe('القالب الرسمي والتصدير', () => {
  it('يحذف شعار المنصة والكتابات الدعائية من الخطة ويضع شعار الوزارة', () => {
    expect(printable).not.toContain('PlatformBrand')
    expect(printable).not.toContain('خطة تعلم أسبوعية')
    expect(printable).toContain('ministry-of-education.svg')
    expect(printable).toContain('<strong>وزارة التعليم</strong>')
    expect(printable).toContain('المدير:')
    expect(printable).toContain('الوكيل:')
  })

  it('يضع النص المعتمد ورابط نمذجة فقط في وسط التذييل', () => {
    expect(printable).toContain('الخطط الأسبوعية الذكية - نمذجة التعلم - www.namthaja.app')
    expect(printable).toContain('href="https://www.namthaja.app"')
    expect(printable).toContain('target="_blank"')
    expect(exporter).toContain("pdf.link(")
    expect(exporter).toContain("url: 'https://www.namthaja.app'")
    expect(exporter).not.toContain("subject: 'الخطط الأسبوعية الذكية - نمذجة التعلم'")
  })

  it('يحرر حقول الإدارة والمدير والوكيل والاسم الأساسي من إعداد المدرسة', () => {
    for (const field of ['educationAdministration', 'principalName', 'vicePrincipalName', 'schoolName']) {
      expect(setup).toContain(field)
    }
  })
})
