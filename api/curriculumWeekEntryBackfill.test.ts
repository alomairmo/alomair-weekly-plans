import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const migration = readFileSync(
  resolve(process.cwd(), 'db/supabase/013_link_week_entries_to_lessons.sql'),
  'utf8',
)

describe('ربط فقرات الأسابيع بدروس قائمة التحرير', () => {
  it('ينشئ درسًا لكل فقرة غير مرتبطة من نصها وأسبوعها وتسلسلها الفعليين', () => {
    expect(migration).toContain('from public.lp_curriculum_week_entries d')
    expect(migration).toContain('where d.lesson_id is null')
    expect(migration).toContain('insert into public.lp_curriculum_lessons')
    expect(migration).toContain('o.entry_text,')
    expect(migration).toContain('o.week,')
    expect(migration).toContain('o.sequence,')
    expect(migration).toContain('o.source_url,')
    expect(migration).toContain("'week-entry:'")
  })

  it('يربط الفقرة بالدرس وينقل نصها إلى العنوان وفق قيد قاعدة البيانات', () => {
    expect(migration).toContain('update public.lp_curriculum_week_entries d')
    expect(migration).toContain('lesson_id = o.lesson_id')
    expect(migration).toContain('entry_text = null')
    expect(migration).toContain('d.course_id = o.course_id')
    expect(migration).toContain('d.week = o.week')
    expect(migration).toContain('d.sequence = o.sequence')
  })

  it('يحفظ نص المقطع كاملًا بدل الاكتفاء باسم السورة', () => {
    expect(migration).toContain('title,')
    expect(migration).toContain('o.entry_text,')
    expect(migration).not.toContain('split_part(')
    expect(migration).not.toContain('regexp_replace(')
  })

  it('يضيف واجب التلاوة والحفظ والأهداف المناسبة عند وجود النشاطين', () => {
    expect(migration).toContain("d.entry_text ~ 'تلاوة[[:space:]]+سورة'")
    expect(migration).toContain("d.entry_text ~ 'حفظ[[:space:]]+سورة'")
    expect(migration).toContain('قراءة مقطع التلاوة المحدد قراءة صحيحة.')
    expect(migration).toContain('حفظ مقطع الحفظ المحدد واستظهاره.')
    expect(migration).toContain('التلاوة: تجهيز المقطع التالي في التلاوة، والاستماع لتلاوة صحيحة له، والتجاهز لقراءته.')
    expect(migration).toContain("'الحفظ: حفظ المقطع التالي.'")
  })

  it('لا يخترع أهدافًا أو واجب قرآن للفقرات الأخرى', () => {
    expect(migration).toContain("else '[]'::jsonb")
    expect(migration).toContain("else ''")
    expect(migration).not.toContain('حل تمارين الدرس في الكتاب المدرسي.')
  })

  it('لا يعدل خطط المدارس ولا يحذف بيانات ولا يعيد استيراد المنهج', () => {
    expect(migration).not.toMatch(/lp_weekly_plan_entries|lp_schools|lp_subjects|lp_schedule_lessons/)
    expect(migration).not.toMatch(/\b(delete|truncate|drop)\b/i)
    expect(migration).not.toMatch(/\b(copy|lo_import|pg_read_file)\b/i)
    expect(migration).not.toMatch(/disable\s+row\s+level\s+security/i)
  })
})
