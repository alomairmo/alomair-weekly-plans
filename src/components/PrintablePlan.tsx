import { forwardRef } from 'react'
import type {
  SchoolBootstrap,
  SchoolClass,
  SchoolTeacher,
  WeeklyPlanEntry,
} from '@contracts/lessonPlans'
import { days, planWeeks } from '@/data/weeklyPlan'
import { getVisiblePlanPeriods, planFor } from '@/lib/planTable'
import { educationAdministrationLabel, officialSchoolName } from '@/lib/officialPlan'
import '../plan-options.css'
import '../official-plan.css'

export type PrintablePlanProps = {
  data: SchoolBootstrap
  entries: WeeklyPlanEntry[]
  week: number
  view: 'class' | 'teacher'
  target: SchoolClass | SchoolTeacher
  interactive?: boolean
  showTeacherName?: boolean
  onEdit?: (classId: string, subjectId: string, scheduleLessonId: string) => void
}

type LessonBlock = {
  key: string
  title: string
  objectives: string[]
  homework: string
}

function lessonBlocks(entry: WeeklyPlanEntry): LessonBlock[] {
  const hasManualContent = entry.customTitle !== null || entry.objectives !== null || entry.homework !== null
  if (!hasManualContent && entry.lessons.length > 0) {
    return entry.lessons.map((lesson) => ({
      key: lesson.id,
      title: lesson.title,
      objectives: lesson.objectives,
      homework: lesson.homework,
    }))
  }
  return [{
    key: entry.id,
    title: entry.title || 'لم يحدد عنوان الدرس',
    objectives: entry.objectives ?? entry.defaultObjectives,
    homework: entry.homework ?? entry.defaultHomework,
  }]
}

const PrintablePlan = forwardRef<HTMLElement, PrintablePlanProps>(function PrintablePlan(
  { data, entries, week, view, target, interactive = false, showTeacherName = true, onEdit },
  ref,
) {
  const weekInfo = planWeeks.find((item) => item.number === week)
  const targetClass = view === 'class' ? target as SchoolClass : null
  const targetTeacher = view === 'teacher' ? target as SchoolTeacher : null
  const targetClasses = targetClass
    ? [targetClass]
    : data.classes.filter((schoolClass) => data.assignments.some((assignment) =>
      assignment.teacherId === targetTeacher?.id && assignment.classId === schoolClass.id
    ))
  const schoolName = officialSchoolName(data.school.name, targetClasses.map((schoolClass) => schoolClass.stage))
  const educationAdministration = educationAdministrationLabel(data.school.educationAdministration)
  const slots = data.lessons.filter((lesson) =>
    targetClass
      ? lesson.classId === targetClass.id
      : data.assignments.some((assignment) =>
        assignment.teacherId === targetTeacher?.id
        && assignment.classId === lesson.classId
        && assignment.subjectId === lesson.subjectId
      ),
  )
  const visiblePeriods = getVisiblePlanPeriods(slots)

  return (
    <section className="plan-sheet" ref={ref} dir="rtl" aria-label={`خطة ${target.name} للأسبوع ${week}`}>
      <header className="plan-sheet-header official-header">
        <div className="official-ministry-copy">
          <strong>وزارة التعليم</strong>
          {educationAdministration && <span>{educationAdministration}</span>}
          <h2>{schoolName}</h2>
        </div>
        <div className="plan-sheet-meta">
          <strong>{view === 'class' ? `الفصل: ${target.name}` : `المعلم: ${target.name}`}</strong>
          <span>الأسبوع {week} · {weekInfo?.dates ?? ''}</span>
        </div>
        <img
          className="official-ministry-logo"
          src={`${import.meta.env.BASE_URL}ministry-of-education.svg`}
          alt="شعار وزارة التعليم"
          width="831"
          height="637"
        />
      </header>
      <div className="plan-grid-wrap">
        <table className="plan-grid">
          <thead>
            <tr>
              <th className="period-heading">الحصة</th>
              {days.map((day) => <th key={day}>{day}</th>)}
            </tr>
          </thead>
          <tbody>
            {visiblePeriods.map((period) => (
              <tr key={period}>
                <th className="period-cell">{period}</th>
                {days.map((_, day) => {
                  const slot = slots.find((lesson) => lesson.day === day && lesson.period === period)
                  if (!slot) return <td className="empty-slot" key={day}>—</td>
                  const subject = data.subjects.find((item) => item.id === slot.subjectId)
                  const className = data.classes.find((item) => item.id === slot.classId)?.name ?? ''
                  const teacher = data.teachers.find((item) => item.id === slot.teacherId)?.name ?? ''
                  const entry = planFor(entries, slot.classId, slot.subjectId, slot.id)
                  const blocks = entry ? lessonBlocks(entry) : []
                  const content = (
                    <>
                      <span className="slot-topline">
                        <strong>{subject?.name ?? 'مادة'}</strong>
                        {view === 'class'
                          ? showTeacherName && teacher ? <small className="slot-teacher-name">{teacher}</small> : null
                          : <small>{className}</small>}
                      </span>
                      {entry ? (
                        <>
                          {blocks.map((block) => (
                            <span className="slot-lesson" key={block.key}>
                              {blocks.length > 1 && <span className="slot-lesson-count">درس {blocks.findIndex((item) => item.key === block.key) + 1}</span>}
                              <b>{block.title}</b>
                              {block.objectives.length > 0 && (
                                <span className="slot-objectives">
                                  {block.objectives.slice(0, 3).map((objective, index) => (
                                    <span key={index}>• {objective}</span>
                                  ))}
                                </span>
                              )}
                              {block.homework && <span className="slot-homework"><b>الواجب:</b> {block.homework}</span>}
                            </span>
                          ))}
                        </>
                      ) : (
                        <span className="slot-undistributed">لم تُوزّع الخطة</span>
                      )}
                    </>
                  )
                  return (
                    <td key={day} className={entry ? 'filled-slot' : ''}>
                      {interactive ? (
                        <button type="button" className="slot-button" onClick={() => onEdit?.(slot.classId, slot.subjectId, slot.id)}>
                          {content}
                        </button>
                      ) : content}
                    </td>
                  )
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <footer className="plan-sheet-footer official-footer">
        <span>المدير: {data.school.principalName ?? ''}</span>
        <a href="https://www.namthaja.app" target="_blank" rel="noreferrer">
          الخطط الأسبوعية الذكية - نمذجة التعلم - www.namthaja.app
        </a>
        <span>الوكيل: {data.school.vicePrincipalName ?? ''}</span>
      </footer>
    </section>
  )
})

export default PrintablePlan
