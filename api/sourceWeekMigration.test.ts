import { readFileSync } from 'node:fs'
import path from 'node:path'
import { describe, expect, it } from 'vitest'

const root = path.resolve(import.meta.dirname, '..')
const router = readFileSync(path.join(root, 'api/lessonPlansRouter.ts'), 'utf8')
const weeklyPlans = readFileSync(path.join(root, 'src/components/WeeklyPlans.tsx'), 'utf8')

describe('أسبوع المنهج المصدر', () => {
  it('يرسل sourceWeek مستقلًا إلى RPC مع أسبوع الخطة', () => {
    expect(router).toContain('sourceWeek: week')
    expect(router).toContain('p_source_week: input.sourceWeek')
    expect(weeklyPlans).toContain('applyPlan.mutate({ token, week, sourceWeek, classIds, subjectIds })')
  })

  it('يتبع أسبوع الخطة افتراضيًا ويثبت بعد التخصيص اليدوي', () => {
    expect(weeklyPlans).toContain('const [sourceWeek, setSourceWeek] = useState(week)')
    expect(weeklyPlans).toContain('if (!sourceWeekCustomized) setSourceWeek(nextWeek)')
    expect(weeklyPlans).toContain('setSourceWeekCustomized(true)')
    expect(weeklyPlans).toContain('className="source-week-picker"')
  })
})
