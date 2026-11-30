-- توثيق الترحيل المطبق باسم official_school_plan_fields؛ لا يعاد تطبيقه.
-- أعيدت تعريفات الدوال من قاعدة البيانات الحية لحفظ مرجع المصدر.
alter table public.lp_schools
  add column education_administration text,
  add column principal_name text,
  add column vice_principal_name text;

create or replace function public.lp_bootstrap(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
begin
  select * into v from public.lp_auth(p_token);
  return jsonb_build_object(
    'school', (select jsonb_build_object(
      'id', s.id,
      'code', s.code,
      'name', s.name,
      'educationAdministration', s.education_administration,
      'principalName', s.principal_name,
      'vicePrincipalName', s.vice_principal_name
    ) from public.lp_schools s where s.id = v.school_id),
    'role', v.role,
    'teacherId', v.teacher_id,
    'classes', coalesce((select jsonb_agg(jsonb_build_object(
      'id', c.id, 'name', c.name, 'stage', c.stage, 'sortOrder', c.sort_order
    ) order by c.sort_order, c.name) from public.lp_classes c
      where c.school_id = v.school_id and c.active
        and (v.role = 'admin' or exists (
          select 1 from public.lp_teacher_assignments a
          where a.class_id = c.id and a.teacher_id = v.teacher_id
        ))), '[]'::jsonb),
    'subjects', coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'classId', s.class_id, 'name', s.name,
      'curriculumKey', s.curriculum_key, 'sortOrder', s.sort_order
    ) order by s.sort_order, s.name) from public.lp_subjects s
      where s.school_id = v.school_id
        and (v.role = 'admin' or exists (
          select 1 from public.lp_teacher_assignments a
          where a.subject_id = s.id and a.teacher_id = v.teacher_id
        ))), '[]'::jsonb),
    'teachers', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.name)
      from public.lp_teachers t
      where t.school_id = v.school_id and t.active
        and (v.role = 'admin' or t.id = v.teacher_id)), '[]'::jsonb),
    'assignments', coalesce((select jsonb_agg(jsonb_build_object(
      'id', a.id, 'teacherId', a.teacher_id, 'classId', a.class_id, 'subjectId', a.subject_id
    )) from public.lp_teacher_assignments a
      where a.school_id = v.school_id
        and (v.role = 'admin' or a.teacher_id = v.teacher_id)), '[]'::jsonb),
    'lessons', coalesce((select jsonb_agg(jsonb_build_object(
      'id', l.id, 'classId', l.class_id, 'subjectId', l.subject_id,
      'teacherId', l.teacher_id, 'day', l.day, 'period', l.period
    ) order by l.day, l.period) from public.lp_schedule_lessons l
      where l.school_id = v.school_id
        and (v.role = 'admin' or exists (
          select 1 from public.lp_teacher_assignments a
          where a.school_id = v.school_id and a.teacher_id = v.teacher_id
            and a.class_id = l.class_id and a.subject_id = l.subject_id
        ))), '[]'::jsonb)
  );
end;
$$;

create or replace function public.lp_save_setup(p_token text, p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
  r record;
  v_subject_row record;
  v_assignment_row record;
  v_lesson_row record;
begin
  select * into v from public.lp_auth(p_token);
  if v.role <> 'admin' then
    raise exception 'هذه العملية للإداري فقط' using errcode = '42501';
  end if;

  if p_payload ? 'schoolName' then
    update public.lp_schools set name = btrim(p_payload->>'schoolName') where id = v.school_id;
  end if;
  if p_payload ? 'educationAdministration' then
    update public.lp_schools
      set education_administration = nullif(btrim(p_payload->>'educationAdministration'), '')
      where id = v.school_id;
  end if;
  if p_payload ? 'principalName' then
    update public.lp_schools
      set principal_name = nullif(btrim(p_payload->>'principalName'), '')
      where id = v.school_id;
  end if;
  if p_payload ? 'vicePrincipalName' then
    update public.lp_schools
      set vice_principal_name = nullif(btrim(p_payload->>'vicePrincipalName'), '')
      where id = v.school_id;
  end if;

  for r in select * from jsonb_to_recordset(coalesce(p_payload->'classes', '[]'::jsonb))
    as x(id uuid, name text, stage text, sort_order integer, subjects jsonb)
  loop
    if exists (select 1 from public.lp_classes where id = r.id and school_id <> v.school_id) then
      raise exception 'معرف فصل غير صالح' using errcode = '42501';
    end if;
    insert into public.lp_classes(id, school_id, name, stage, sort_order)
    values (r.id, v.school_id, btrim(r.name), btrim(r.stage), coalesce(r.sort_order, 0))
    on conflict (id) do update set name = excluded.name, stage = excluded.stage, sort_order = excluded.sort_order;

    for v_subject_row in select * from jsonb_to_recordset(coalesce(r.subjects, '[]'::jsonb))
      as x(id uuid, name text, curriculum_key text, sort_order integer)
    loop
      if exists (select 1 from public.lp_subjects where id = v_subject_row.id and school_id <> v.school_id) then
        raise exception 'معرف مادة غير صالح' using errcode = '42501';
      end if;
      insert into public.lp_subjects(id, school_id, class_id, name, curriculum_key, sort_order)
      values (v_subject_row.id, v.school_id, r.id, btrim(v_subject_row.name), nullif(btrim(v_subject_row.curriculum_key), ''), coalesce(v_subject_row.sort_order, 0))
      on conflict (id) do update set name = excluded.name, curriculum_key = excluded.curriculum_key,
        sort_order = excluded.sort_order, class_id = excluded.class_id;
    end loop;
  end loop;

  for r in select * from jsonb_to_recordset(coalesce(p_payload->'teachers', '[]'::jsonb))
    as x(id uuid, name text, assignments jsonb)
  loop
    if exists (select 1 from public.lp_teachers where id = r.id and school_id <> v.school_id) then
      raise exception 'معرف معلم غير صالح' using errcode = '42501';
    end if;
    insert into public.lp_teachers(id, school_id, name)
    values (r.id, v.school_id, btrim(r.name))
    on conflict (id) do update set name = excluded.name;

    for v_assignment_row in select * from jsonb_to_recordset(coalesce(r.assignments, '[]'::jsonb))
      as x(class_id uuid, subject_id uuid)
    loop
      if not exists (select 1 from public.lp_subjects subject
        where subject.id = v_assignment_row.subject_id and subject.class_id = v_assignment_row.class_id and subject.school_id = v.school_id) then
        raise exception 'تعيين مادة خارج الفصل أو المدرسة' using errcode = '22023';
      end if;
      insert into public.lp_teacher_assignments(school_id, teacher_id, class_id, subject_id)
      values (v.school_id, r.id, v_assignment_row.class_id, v_assignment_row.subject_id)
      on conflict (class_id, subject_id) do update set teacher_id = excluded.teacher_id;
    end loop;
  end loop;

  for v_lesson_row in select * from jsonb_to_recordset(coalesce(p_payload->'lessons', '[]'::jsonb))
    as x(id uuid, class_id uuid, subject_id uuid, teacher_id uuid, day smallint, period smallint)
  loop
    if not exists (select 1 from public.lp_subjects subject
      where subject.id = v_lesson_row.subject_id
        and subject.class_id = v_lesson_row.class_id
        and subject.school_id = v.school_id) then
      raise exception 'حصة بمادة خارج الفصل أو المدرسة' using errcode = '22023';
    end if;
    if v_lesson_row.teacher_id is not null and not exists (
      select 1 from public.lp_teacher_assignments assignment
      where assignment.school_id = v.school_id
        and assignment.teacher_id = v_lesson_row.teacher_id
        and assignment.class_id = v_lesson_row.class_id
        and assignment.subject_id = v_lesson_row.subject_id
    ) then
      raise exception 'المعلم غير معين لهذه المادة في هذا الفصل' using errcode = '22023';
    end if;
    if v_lesson_row.id is not null and exists (
      select 1 from public.lp_schedule_lessons lesson
      where lesson.id = v_lesson_row.id and lesson.school_id <> v.school_id
    ) then
      raise exception 'معرف حصة غير صالح' using errcode = '42501';
    end if;
    if v_lesson_row.id is not null and exists (
      select 1 from public.lp_schedule_lessons lesson
      where lesson.id = v_lesson_row.id and lesson.school_id = v.school_id
    ) then
      update public.lp_schedule_lessons set
        class_id = v_lesson_row.class_id,
        subject_id = v_lesson_row.subject_id,
        teacher_id = v_lesson_row.teacher_id,
        day = v_lesson_row.day,
        period = v_lesson_row.period
      where id = v_lesson_row.id and school_id = v.school_id;
    else
      insert into public.lp_schedule_lessons(id, school_id, class_id, subject_id, teacher_id, day, period)
      values (
        coalesce(v_lesson_row.id, gen_random_uuid()),
        v.school_id,
        v_lesson_row.class_id,
        v_lesson_row.subject_id,
        v_lesson_row.teacher_id,
        v_lesson_row.day,
        v_lesson_row.period
      )
      on conflict (class_id, day, period) do update set
        subject_id = excluded.subject_id,
        teacher_id = excluded.teacher_id;
    end if;
  end loop;

  if p_payload ? 'removeLessonIds' then
    delete from public.lp_schedule_lessons l
    using jsonb_array_elements_text(p_payload->'removeLessonIds') as removed(id)
    where l.school_id = v.school_id and l.id = removed.id::uuid;
  end if;

  return public.lp_bootstrap(p_token);
end;
$$;
