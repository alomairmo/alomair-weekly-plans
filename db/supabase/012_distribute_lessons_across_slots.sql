-- توزيع جميع دروس أسبوع المصدر على حصص المادة، مع إبقاء بيانات المنهج العام دون كتابة.
alter table public.lp_weekly_plan_entries
  drop constraint lp_weekly_plan_entries_class_subject_week_key;

alter table public.lp_weekly_plan_entries
  add column schedule_lesson_id uuid,
  add column lesson_ids uuid[] not null default '{}';

create unique index lp_weekly_plan_entries_slot_key
  on public.lp_weekly_plan_entries (class_id, subject_id, week, schedule_lesson_id)
  nulls not distinct;

create index lp_weekly_plan_entries_schedule_lesson_idx
  on public.lp_weekly_plan_entries (schedule_lesson_id)
  where schedule_lesson_id is not null;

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
  v_slot record;
  v_inserted integer := 0;
  v_reset integer := 0;
  v_source_lesson_ids uuid[];
  v_source_titles text[];
  v_source_count integer;
  v_slot_count integer;
  v_slot_index integer;
  v_start_index integer;
  v_end_index integer;
  v_slot_lesson_ids uuid[];
  v_slot_lesson_id uuid;
  v_slot_custom_title text;
  v_legacy_id uuid;
  v_existing_id uuid;
  v_had_plan boolean;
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
    -- جميع فقرات أسبوع المصدر مرتبة، وليست الفقرة الأولى فقط.
    select
      array_agg(d.lesson_id order by d.sequence),
      array_agg(d.entry_text order by d.sequence)
    into v_source_lesson_ids, v_source_titles
    from public.lp_curriculum_courses cc
    join public.lp_curriculum_week_entries d
      on d.course_id = cc.id and d.week = p_source_week
    where cc.key = r.curriculum_key;

    if v_source_lesson_ids is null then
      select
        array_agg(cl.id order by cl.sequence, cl.title),
        array_agg(null::text order by cl.sequence, cl.title)
      into v_source_lesson_ids, v_source_titles
      from public.lp_curriculum_courses cc
      join public.lp_curriculum_lessons cl
        on cl.course_id = cc.id and cl.week = p_source_week
      where cc.key = r.curriculum_key
        and (
          cl.source_key is not null
          or not exists (
            select 1 from public.lp_curriculum_lessons sourced
            where sourced.course_id = cc.id and sourced.source_key is not null
          )
        );
    end if;

    v_source_lesson_ids := coalesce(v_source_lesson_ids, '{}');
    v_source_titles := coalesce(v_source_titles, '{}');
    v_source_count := cardinality(v_source_lesson_ids);

    select count(*) into v_slot_count
    from public.lp_schedule_lessons l
    where l.school_id = v.school_id and l.class_id = r.class_id and l.subject_id = r.subject_id;

    select exists (
      select 1 from public.lp_weekly_plan_entries e
      where e.school_id = v.school_id and e.class_id = r.class_id
        and e.subject_id = r.subject_id and e.week = p_week
    ) into v_had_plan;

    select e.id into v_legacy_id
    from public.lp_weekly_plan_entries e
    where e.school_id = v.school_id and e.class_id = r.class_id
      and e.subject_id = r.subject_id and e.week = p_week and e.schedule_lesson_id is null
    limit 1;

    v_slot_index := 0;
    for v_slot in
      select l.id
      from public.lp_schedule_lessons l
      where l.school_id = v.school_id and l.class_id = r.class_id and l.subject_id = r.subject_id
      order by l.day, l.period, l.id
    loop
      if v_source_count = 0 then
        v_slot_lesson_ids := '{}';
        v_slot_custom_title := null;
      elsif v_slot_count >= v_source_count then
        -- مثال: درسان وأربع حصص = 1،1،2،2؛ وأربعة دروس وخمس حصص = 1،2،3،4،4.
        v_start_index := ceil((v_slot_index + 1) * v_source_count::numeric / v_slot_count)::integer;
        v_end_index := v_start_index;
        v_slot_lesson_ids := coalesce(v_source_lesson_ids[v_start_index:v_end_index], '{}');
        select string_agg(value, ' + ') into v_slot_custom_title
        from unnest(v_source_titles[v_start_index:v_end_index]) as item(value)
        where nullif(btrim(value), '') is not null;
      else
        -- مثال: ثلاثة دروس وحصتان = الدرسان 1 و2 في الحصة الأولى، والدرس 3 في الثانية.
        v_start_index := ceil(v_slot_index * v_source_count::numeric / v_slot_count)::integer + 1;
        v_end_index := ceil((v_slot_index + 1) * v_source_count::numeric / v_slot_count)::integer;
        v_slot_lesson_ids := coalesce(v_source_lesson_ids[v_start_index:v_end_index], '{}');
        select string_agg(value, ' + ') into v_slot_custom_title
        from unnest(v_source_titles[v_start_index:v_end_index]) as item(value)
        where nullif(btrim(value), '') is not null;
      end if;

      select source.id into v_slot_lesson_id
      from unnest(v_slot_lesson_ids) with ordinality as source(id, position)
      where source.id is not null
      order by source.position
      limit 1;

      select e.id into v_existing_id
      from public.lp_weekly_plan_entries e
      where e.school_id = v.school_id and e.class_id = r.class_id
        and e.subject_id = r.subject_id and e.week = p_week
        and e.schedule_lesson_id = v_slot.id
      limit 1;

      if v_slot_index = 0 and v_legacy_id is not null then
        -- ننقل السجل القديم نفسه إلى أول حصة، ولا نحذفه أو ننشئ نسخة مكررة منه.
        update public.lp_weekly_plan_entries e set
          schedule_lesson_id = v_slot.id,
          lesson_ids = case when p_reset_edits then v_slot_lesson_ids else e.lesson_ids end,
          lesson_id = case when p_reset_edits then v_slot_lesson_id else e.lesson_id end,
          custom_title = case when p_reset_edits then v_slot_custom_title else e.custom_title end,
          objectives = case when p_reset_edits then null else e.objectives end,
          homework_text = case when p_reset_edits then null else e.homework_text end,
          updated_by = case when p_reset_edits then v.teacher_id else e.updated_by end,
          updated_at = case when p_reset_edits then now() else e.updated_at end
        where e.id = v_legacy_id;
        v_legacy_id := null;
      elsif v_existing_id is not null then
        if p_reset_edits then
          update public.lp_weekly_plan_entries e set
            lesson_ids = v_slot_lesson_ids,
            lesson_id = v_slot_lesson_id,
            custom_title = v_slot_custom_title,
            objectives = null,
            homework_text = null,
            updated_by = v.teacher_id,
            updated_at = now()
          where e.id = v_existing_id;
        end if;
      else
        insert into public.lp_weekly_plan_entries(
          school_id, class_id, subject_id, week, schedule_lesson_id,
          lesson_id, lesson_ids, custom_title, updated_by
        ) values (
          v.school_id, r.class_id, r.subject_id, p_week, v_slot.id,
          v_slot_lesson_id, v_slot_lesson_ids, v_slot_custom_title, v.teacher_id
        )
        on conflict (class_id, subject_id, week, schedule_lesson_id) do nothing;
      end if;
      v_slot_index := v_slot_index + 1;
    end loop;

    if p_reset_edits then
      if v_had_plan then v_reset := v_reset + 1; else v_inserted := v_inserted + 1; end if;
    elsif not v_had_plan then
      v_inserted := v_inserted + 1;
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
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, p_reset_edits, p_week);
$$;

create or replace function public.lp_apply_plan(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[],
  p_source_week smallint
)
returns jsonb
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, true, p_source_week);
$$;

create or replace function public.lp_apply_plan(
  p_token text,
  p_week smallint,
  p_class_ids uuid[],
  p_subject_ids uuid[]
)
returns jsonb
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select public.lp_apply_plan_internal(p_token, p_week, p_class_ids, p_subject_ids, true, p_week);
$$;

revoke all on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) from public, anon, authenticated;
revoke all on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean) from public, anon, authenticated;
grant execute on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean, smallint) to service_role;
grant execute on function public.lp_apply_plan_internal(text, smallint, uuid[], uuid[], boolean) to service_role;

create or replace function public.lp_get_plan(p_token text, p_week smallint)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
begin
  select * into v from public.lp_auth(p_token);
  if p_week not between 1 and 40 then
    raise exception 'رقم الأسبوع غير صالح' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id,
      'classId', e.class_id,
      'subjectId', e.subject_id,
      'week', e.week,
      'scheduleLessonId', e.schedule_lesson_id,
      'lessonId', coalesce(e.lesson_id, first_lesson.id),
      'lessonIds', case
        when cardinality(e.lesson_ids) > 0 then to_jsonb(e.lesson_ids)
        when e.lesson_id is not null then jsonb_build_array(e.lesson_id)
        else '[]'::jsonb
      end,
      'lessons', coalesce(lesson_data.lessons, '[]'::jsonb),
      'customTitle', e.custom_title,
      'objectives', e.objectives,
      'homework', e.homework_text,
      'title', coalesce(e.custom_title, lesson_data.titles, first_lesson.title),
      'defaultObjectives', coalesce(first_lesson.objectives, '[]'::jsonb),
      'defaultHomework', coalesce(first_lesson.homework_text, ''),
      'updatedAt', e.updated_at
    ) order by e.class_id, e.subject_id, e.schedule_lesson_id)
    from public.lp_weekly_plan_entries e
    left join lateral (
      select source.id
      from unnest(
        case when cardinality(e.lesson_ids) > 0 then e.lesson_ids else array[e.lesson_id] end
      ) with ordinality as source(id, position)
      where source.id is not null
      order by source.position
      limit 1
    ) selected_first on true
    left join public.lp_curriculum_lessons first_lesson on first_lesson.id = selected_first.id
    left join lateral (
      select
        jsonb_agg(jsonb_build_object(
          'id', cl.id,
          'title', cl.title,
          'objectives', cl.objectives,
          'homework', cl.homework_text
        ) order by source.position) as lessons,
        string_agg(cl.title, ' + ' order by source.position) as titles
      from unnest(
        case when cardinality(e.lesson_ids) > 0 then e.lesson_ids else array[e.lesson_id] end
      ) with ordinality as source(id, position)
      join public.lp_curriculum_lessons cl on cl.id = source.id
    ) lesson_data on true
    where e.school_id = v.school_id and e.week = p_week
      and (v.role = 'admin' or exists (
        select 1 from public.lp_teacher_assignments a
        where a.school_id = v.school_id and a.teacher_id = v.teacher_id
          and a.class_id = e.class_id and a.subject_id = e.subject_id
      ))
  ), '[]'::jsonb);
end;
$$;

create or replace function public.lp_update_plan(
  p_token text,
  p_class_id uuid,
  p_subject_id uuid,
  p_week smallint,
  p_patch jsonb,
  p_schedule_lesson_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
begin
  select * into v from public.lp_auth(p_token);
  if p_week not between 1 and 40 then
    raise exception 'رقم الأسبوع غير صالح' using errcode = '22023';
  end if;
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then
    raise exception 'بيانات التعديل غير صالحة' using errcode = '22023';
  end if;
  if p_patch ? 'title' and char_length(coalesce(p_patch->>'title', '')) > 1000 then
    raise exception 'عنوان الدرس أطول من الحد المسموح' using errcode = '22023';
  end if;
  if p_patch ? 'homework' and char_length(coalesce(p_patch->>'homework', '')) > 4000 then
    raise exception 'نص الواجب أطول من الحد المسموح' using errcode = '22023';
  end if;
  if p_schedule_lesson_id is not null and not exists (
    select 1 from public.lp_schedule_lessons l
    where l.id = p_schedule_lesson_id and l.school_id = v.school_id
      and l.class_id = p_class_id and l.subject_id = p_subject_id
  ) then
    raise exception 'الحصة لا تتبع هذا الفصل والمادة' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.lp_weekly_plan_entries e
    where e.school_id = v.school_id and e.class_id = p_class_id
      and e.subject_id = p_subject_id and e.week = p_week
      and (p_schedule_lesson_id is null or e.schedule_lesson_id = p_schedule_lesson_id)
      and (v.role = 'admin' or exists (
        select 1 from public.lp_teacher_assignments a
        where a.school_id = v.school_id and a.teacher_id = v.teacher_id
          and a.class_id = e.class_id and a.subject_id = e.subject_id
      ))
  ) then
    raise exception 'وزّع الخطة أولًا أو تحقق من الصلاحية' using errcode = '42501';
  end if;
  if p_patch ? 'objectives'
    and jsonb_typeof(p_patch->'objectives') is distinct from 'null'
    and (
      jsonb_typeof(p_patch->'objectives') <> 'array'
      or jsonb_array_length(p_patch->'objectives') > 3
    )
  then
    raise exception 'الأهداف ثلاثة كحد أقصى' using errcode = '22023';
  end if;
  if p_patch ? 'objectives'
    and jsonb_typeof(p_patch->'objectives') = 'array'
    and exists (
      select 1 from jsonb_array_elements(p_patch->'objectives') as item(value)
      where jsonb_typeof(item.value) <> 'string'
        or char_length(item.value #>> '{}') > 1000
    )
  then
    raise exception 'صيغة أحد الأهداف غير صالحة' using errcode = '22023';
  end if;

  update public.lp_weekly_plan_entries e set
    custom_title = case when p_patch ? 'title' then nullif(btrim(p_patch->>'title'), '') else e.custom_title end,
    objectives = case
      when p_patch ? 'objectives' then
        case when jsonb_typeof(p_patch->'objectives') = 'null' then null else p_patch->'objectives' end
      else e.objectives
    end,
    homework_text = case when p_patch ? 'homework' then p_patch->>'homework' else e.homework_text end,
    updated_by = v.teacher_id,
    updated_at = now()
  where e.school_id = v.school_id and e.class_id = p_class_id
    and e.subject_id = p_subject_id and e.week = p_week
    and (p_schedule_lesson_id is null or e.schedule_lesson_id = p_schedule_lesson_id);
  return public.lp_get_plan(p_token, p_week);
end;
$$;

create or replace function public.lp_update_plan(
  p_token text,
  p_class_id uuid,
  p_subject_id uuid,
  p_week smallint,
  p_patch jsonb
)
returns jsonb
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select public.lp_update_plan(p_token, p_class_id, p_subject_id, p_week, p_patch, null);
$$;

create or replace function public.lp_set_plan_lesson(
  p_token text,
  p_class_id uuid,
  p_subject_id uuid,
  p_week smallint,
  p_lesson_id uuid,
  p_schedule_lesson_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v record;
  v_key text;
begin
  select * into v from public.lp_auth(p_token);
  if p_week not between 1 and 40 then
    raise exception 'رقم الأسبوع غير صالح' using errcode = '22023';
  end if;
  select s.curriculum_key into v_key
  from public.lp_subjects s
  where s.id = p_subject_id and s.class_id = p_class_id and s.school_id = v.school_id
    and (v.role = 'admin' or exists (
      select 1 from public.lp_teacher_assignments a
      where a.school_id = s.school_id and a.teacher_id = v.teacher_id
        and a.class_id = s.class_id and a.subject_id = s.id
    ));
  if not found then
    raise exception 'لا تملك صلاحية تعديل هذه المادة' using errcode = '42501';
  end if;
  if p_lesson_id is not null and not exists (
    select 1 from public.lp_curriculum_lessons l
    join public.lp_curriculum_courses c on c.id = l.course_id
    where l.id = p_lesson_id and c.key = v_key
  ) then
    raise exception 'الدرس لا يتبع منهج هذه المادة' using errcode = '22023';
  end if;
  if p_schedule_lesson_id is not null and not exists (
    select 1 from public.lp_schedule_lessons l
    where l.id = p_schedule_lesson_id and l.school_id = v.school_id
      and l.class_id = p_class_id and l.subject_id = p_subject_id
  ) then
    raise exception 'الحصة لا تتبع هذا الفصل والمادة' using errcode = '22023';
  end if;

  insert into public.lp_weekly_plan_entries(
    school_id, class_id, subject_id, week, schedule_lesson_id,
    lesson_id, lesson_ids, custom_title, objectives, homework_text, updated_by, updated_at
  ) values (
    v.school_id, p_class_id, p_subject_id, p_week, p_schedule_lesson_id,
    p_lesson_id, case when p_lesson_id is null then '{}' else array[p_lesson_id] end,
    null, null, null, v.teacher_id, now()
  )
  on conflict (class_id, subject_id, week, schedule_lesson_id) do update set
    lesson_id = excluded.lesson_id,
    lesson_ids = excluded.lesson_ids,
    custom_title = null,
    objectives = null,
    homework_text = null,
    updated_by = excluded.updated_by,
    updated_at = now();
  return public.lp_get_plan(p_token, p_week);
end;
$$;

create or replace function public.lp_set_plan_lesson(
  p_token text,
  p_class_id uuid,
  p_subject_id uuid,
  p_week smallint,
  p_lesson_id uuid
)
returns jsonb
language sql
security definer
set search_path = public, extensions, pg_temp
as $$
  select public.lp_set_plan_lesson(p_token, p_class_id, p_subject_id, p_week, p_lesson_id, null);
$$;

revoke all on function public.lp_update_plan(text, uuid, uuid, smallint, jsonb, uuid) from public;
revoke all on function public.lp_set_plan_lesson(text, uuid, uuid, smallint, uuid, uuid) from public;
grant execute on function public.lp_update_plan(text, uuid, uuid, smallint, jsonb, uuid) to anon, authenticated, service_role;
grant execute on function public.lp_set_plan_lesson(text, uuid, uuid, smallint, uuid, uuid) to anon, authenticated, service_role;
