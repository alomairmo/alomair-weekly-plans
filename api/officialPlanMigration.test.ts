import { readFileSync } from 'node:fs'
import path from 'node:path'
import { describe, expect, it } from 'vitest'

const root = path.resolve(import.meta.dirname, '..')
const officialFields = readFileSync(path.join(root, 'db/supabase/010_official_school_plan_fields.sql'), 'utf8')
const sourceWeek = readFileSync(path.join(root, 'db/supabase/011_curriculum_source_week.sql'), 'utf8')

describe('ترحيل بيانات الخطة الرسمية', () => {
  it('يضيف إدارة التعليم والمدير والوكيل ويعيدها في بيانات المدرسة', () => {
    expect(officialFields).toContain('add column education_administration text')
    expect(officialFields).toContain('add column principal_name text')
    expect(officialFields).toContain('add column vice_principal_name text')
    expect(officialFields).toContain("'educationAdministration', s.education_administration")
    expect(officialFields).toContain("'principalName', s.principal_name")
    expect(officialFields).toContain("'vicePrincipalName', s.vice_principal_name")
  })

  it('يحفظ الحقول بعد التحقق من الإداري دون تعطيل RLS', () => {
    expect(officialFields).toContain("if v.role <> 'admin' then")
    expect(officialFields).toContain("p_payload ? 'educationAdministration'")
    expect(officialFields).toContain("p_payload ? 'principalName'")
    expect(officialFields).toContain("p_payload ? 'vicePrincipalName'")
    expect(officialFields).not.toMatch(/\b(drop\s+table|truncate|disable\s+row\s+level\s+security)\b/i)
  })
})

describe('ترحيل أسبوع المنهج المصدر', () => {
  it('يفصل أسبوع القراءة عن أسبوع الكتابة ويحفظ التواقيع القديمة', () => {
    expect(sourceWeek).toContain('d.week = p_source_week')
    expect(sourceWeek).toContain('cl.week = p_source_week')
    expect(sourceWeek).toContain('existing.week = p_week')
    expect(sourceWeek).toContain('p_reset_edits boolean\n)')
    expect(sourceWeek).toContain('p_reset_edits, p_week)')
    expect(sourceWeek).toContain('p_class_ids uuid[],\n  p_subject_ids uuid[]\n)')
  })

  it('يحمي الدوال الداخلية ولا يكتب في جداول المنهج أو يعطل RLS', () => {
    expect(sourceWeek).toContain('revoke all on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) from public, anon, authenticated')
    expect(sourceWeek).toContain('grant execute on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) to service_role')
    expect(sourceWeek).not.toMatch(/(insert\s+into|update|delete\s+from)\s+public\.lp_curriculum_/i)
    expect(sourceWeek).not.toMatch(/\b(drop\s+table|truncate|disable\s+row\s+level\s+security)\b/i)
  })
})
