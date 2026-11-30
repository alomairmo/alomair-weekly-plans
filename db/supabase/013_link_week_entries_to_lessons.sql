-- توحيد فقرات التوزيع مع دروس قائمة التحرير دون تعديل خطط المدارس.
-- تنشأ الدروس من نصوص الفقرات الموجودة نفسها؛ لا يُستورد منهج ولا يُنشأ محتوى قرآني.
with orphan_entries as (
  select
    d.course_id,
    d.week,
    d.sequence,
    d.entry_text,
    d.source_url,
    md5(
      'lp-curriculum-week-entry:'
      || d.course_id::text || ':' || d.week::text || ':' || d.sequence::text
    )::uuid as lesson_id,
    d.entry_text ~ 'تلاوة[[:space:]]+سورة' as has_recitation,
    d.entry_text ~ 'حفظ[[:space:]]+سورة' as has_memorization
  from public.lp_curriculum_week_entries d
  where d.lesson_id is null
),
inserted_lessons as (
  insert into public.lp_curriculum_lessons (
    id,
    course_id,
    week,
    sequence,
    title,
    objectives,
    homework_text,
    source_url,
    source_key
  )
  select
    o.lesson_id,
    o.course_id,
    o.week,
    o.sequence,
    o.entry_text,
    case
      when o.has_recitation and o.has_memorization then jsonb_build_array(
        'قراءة مقطع التلاوة المحدد قراءة صحيحة.',
        'حفظ مقطع الحفظ المحدد واستظهاره.'
      )
      when o.has_recitation then jsonb_build_array(
        'قراءة مقطع التلاوة المحدد قراءة صحيحة.'
      )
      when o.has_memorization then jsonb_build_array(
        'حفظ مقطع الحفظ المحدد واستظهاره.'
      )
      else '[]'::jsonb
    end,
    case
      when o.has_recitation and o.has_memorization then
        'التلاوة: تجهيز المقطع التالي في التلاوة، والاستماع لتلاوة صحيحة له، والتجاهز لقراءته.'
        || chr(10) || 'الحفظ: حفظ المقطع التالي.'
      when o.has_recitation then
        'تجهيز المقطع التالي في التلاوة، والاستماع لتلاوة صحيحة له، والتجاهز لقراءته.'
      when o.has_memorization then
        'حفظ المقطع التالي.'
      else ''
    end,
    o.source_url,
    'week-entry:' || o.course_id::text || ':' || o.week::text || ':' || o.sequence::text
  from orphan_entries o
  on conflict (id) do nothing
  returning id
)
update public.lp_curriculum_week_entries d
set
  lesson_id = o.lesson_id,
  entry_text = null
from orphan_entries o
where d.course_id = o.course_id
  and d.week = o.week
  and d.sequence = o.sequence;
