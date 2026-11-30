import { readFileSync } from 'node:fs'
import path from 'node:path'
import { describe, expect, it } from 'vitest'
import { distributeLessonIndexes } from '../contracts/lessonDistribution'

const sql = readFileSync(path.resolve(import.meta.dirname, '../db/supabase/012_distribute_lessons_across_slots.sql'), 'utf8')

describe('توزيع دروس المادة على الحصص', () => {
  it('يوزع درسين على أربع حصص: حصتان لكل درس', () => {
    expect(distributeLessonIndexes(4, 2)).toEqual([[0], [0], [1], [1]])
  })

  it('يجمع أول درسين في الحصة الأولى عندما تكون ثلاثة دروس وحصتان', () => {
    expect(distributeLessonIndexes(2, 3)).toEqual([[0, 1], [2]])
  })

  it('يجعل الدرس الرابع في الحصتين الأخيرتين عند أربعة دروس وخمس حصص', () => {
    expect(distributeLessonIndexes(5, 4)).toEqual([[0], [1], [2], [3], [3]])
  })

  it('يحافظ على ترتيب الدروس ويغطيها كلها دون إسقاط', () => {
    for (let lessons = 1; lessons <= 12; lessons += 1) {
      for (let slots = 1; slots <= 12; slots += 1) {
        const distributed = distributeLessonIndexes(slots, lessons)
        expect(distributed).toHaveLength(slots)
        expect(distributed.every((slot) => slot.length > 0)).toBe(true)
        expect([...new Set(distributed.flat())]).toEqual(Array.from({ length: lessons }, (_, index) => index))
        expect(distributed.flat().every((lesson, index, all) => index === 0 || lesson >= all[index - 1])).toBe(true)
      }
    }
  })

  it('يتعامل مع التطابق والمادة بلا دروس والجدول بلا حصص', () => {
    expect(distributeLessonIndexes(3, 3)).toEqual([[0], [1], [2]])
    expect(distributeLessonIndexes(2, 0)).toEqual([[], []])
    expect(distributeLessonIndexes(0, 3)).toEqual([])
  })
})

describe('ترحيل التوزيع على الحصص', () => {
  it('يقرأ جميع فقرات المصدر ويخزن قائمة دروس مستقلة لكل حصة', () => {
    expect(sql).toContain('array_agg(d.lesson_id order by d.sequence)')
    expect(sql).toContain('add column schedule_lesson_id uuid')
    expect(sql).toContain('add column lesson_ids uuid[]')
    expect(sql).toContain('v_source_lesson_ids[v_start_index:v_end_index]')
    expect(sql).not.toContain('-- اقرأ أول فقرة')
  })

  it('يفصل أسبوع القراءة عن أسبوع الكتابة ولا يكتب في جداول المنهج', () => {
    expect(sql).toContain('d.week = p_source_week')
    expect(sql).toContain('cl.week = p_source_week')
    expect(sql).not.toMatch(/(insert\s+into|update|delete\s+from)\s+public\.lp_curriculum_/i)
    expect(sql).not.toMatch(/\b(drop\s+table|truncate|disable\s+row\s+level\s+security)\b/i)
  })

  it('يحافظ على تواقيع الاستدعاء القديمة ودوال أسبوع المصدر', () => {
    expect(sql).toContain('p_reset_edits boolean\n)')
    expect(sql).toContain('p_source_week smallint\n)')
    expect(sql).toContain('p_reset_edits, p_week)')
    expect(sql).toContain('p_patch jsonb\n)')
    expect(sql).toContain('p_lesson_id uuid\n)')
  })
})
