-- توثيق الترحيل المطبق باسم curriculum_source_week؛ لا يعاد تطبيقه.
-- يحتفظ هذا الملف بسلوك التوزيع السابق، ويستبدله 012 بالتوزيع على جميع الحصص.
create or replace function public.lp_apply_plan_internal(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[],
  p_reset_edits boolean,
  p_source_week smallint
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
  r record;
  v_inserted integer := 0;
  v_reset integer := 0;
  v_existed boolean;
  v_lesson_id uuid;
  v_custom_title text;
begin
  select * into v from public.lp_auth(p_token);
  if p_week not between 1 and 40 then
    raise exception 'رقم أسبوع الخطة غير صالح' using errcode = '22023';
  end if;
  if p_source_week not between 1 and 40 then
    raise exception 'رقم أسبوع المنهج المصدر غير صالح' using errcode = '22023';
  end if;
  if coalesce(array_length(p_class_ids, 1), 0) = 0 or coalesce(array_length(p_subject_ids, 1), 0) = 0 then
    raise exception 'اختر فصلًا واحدًا ومادة واحدة على الأقل' using errcode = '22023';
  end if;

  for r in
    select distinct l.class_id, l.subject_id, s.curriculum_key
    from public.lp_schedule_lessons l
    join public.lp_subjects s
      on s.id = l.subject_id and s.class_id = l.class_id and s.school_id = l.school_id
    where l.school_id = v.school_id
      and l.class_id = any(p_class_ids)
      and l.subject_id = any(p_subject_ids)
      and (v.role = 'admin' or exists (
        select 1 from public.lp_teacher_assignments a
        where a.school_id = v.school_id and a.teacher_id = v.teacher_id
          and a.class_id = l.class_id and a.subject_id = l.subject_id
      ))
  loop
    v_lesson_id := null;
    v_custom_title := null;

    -- اقرأ أول فقرة من أسبوع المنهج المصدر، سواء كانت درسًا أو نصًا مثل «مراجعة».
    select d.lesson_id, d.entry_text
    into v_lesson_id, v_custom_title
    from public.lp_curriculum_courses cc
    join public.lp_curriculum_week_entries d
      on d.course_id = cc.id and d.week = p_source_week
    where cc.key = r.curriculum_key
    order by d.sequence
    limit 1;

    if not found then
      select cl.id into v_lesson_id
      from public.lp_curriculum_courses cc
      join public.lp_curriculum_lessons cl
        on cl.course_id = cc.id and cl.week = p_source_week and cl.sequence = 1
      where cc.key = r.curriculum_key
        and (
          cl.source_key is not null
          or not exists (
            select 1 from public.lp_curriculum_lessons sourced
            where sourced.course_id = cc.id and sourced.source_key is not null
          )
        )
      limit 1;
    elsif v_custom_title is not null then
      select d.lesson_id into v_lesson_id
      from public.lp_curriculum_courses cc
      join public.lp_curriculum_week_entries d
        on d.course_id = cc.id and d.week = p_source_week and d.lesson_id is not null
      where cc.key = r.curriculum_key
      order by d.sequence
      limit 1;
    end if;

    select exists (
      select 1 from public.lp_weekly_plan_entries existing
      where existing.school_id = v.school_id
        and existing.class_id = r.class_id
        and existing.subject_id = r.subject_id
        and existing.week = p_week
    ) into v_existed;

    if p_reset_edits then
      insert into public.lp_weekly_plan_entries(
        school_id, class_id, subject_id, week, lesson_id, custom_title, updated_by
      ) values (
        v.school_id, r.class_id, r.subject_id, p_week,
        v_lesson_id, v_custom_title, v.teacher_id
      )
      on conflict (class_id, subject_id, week) do update set
        lesson_id = excluded.lesson_id,
        custom_title = excluded.custom_title,
        objectives = null,
        homework_text = null,
        updated_by = excluded.updated_by,
        updated_at = now();
      if v_existed then
        v_reset := v_reset + 1;
      else
        v_inserted := v_inserted + 1;
      end if;
    else
      insert into public.lp_weekly_plan_entries(
        school_id, class_id, subject_id, week, lesson_id, custom_title, updated_by
      ) values (
        v.school_id, r.class_id, r.subject_id, p_week,
        v_lesson_id, v_custom_title, v.teacher_id
      )
      on conflict (class_id, subject_id, week) do nothing;
      if found then v_inserted := v_inserted + 1; end if;
    end if;
  end loop;
  return jsonb_build_object(
    'inserted', v_inserted,
    'reset', v_reset,
    'plan', public.lp_get_plan(p_token, p_week)
  );
end;
$$;

create or replace function public.lp_apply_plan_internal(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[],
  p_reset_edits boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  return public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, p_reset_edits, p_week);
end;
$$;

create or replace function public.lp_apply_plan(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[],
  p_source_week smallint
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  return public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, true, p_source_week);
end;
$$;

create or replace function public.lp_apply_plan(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
begin
  return public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, true);
end;
$$;

revoke all on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) from public, anon, authenticated;
revoke all on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean) from public, anon, authenticated;
grant execute on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) to service_role;
grant execute on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean) to service_role;
grant execute on function public.lp_apply_plan(text, smallint, uuid[], uuid[], smallint) to anon, authenticated, service_role;
grant execute on function public.lp_apply_plan(text, smallint, uuid[], uuid[]) to anon, authenticated, service_role;
