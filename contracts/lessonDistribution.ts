// يعيد فهارس الدروس الصفرية لكل حصة، مع بقاء دروس كل حصة متتابعة ومرتبة.
export function distributeLessonIndexes(slotCount: number, lessonCount: number): number[][] {
  if (!Number.isInteger(slotCount) || slotCount < 0) throw new Error('عدد الحصص غير صالح')
  if (!Number.isInteger(lessonCount) || lessonCount < 0) throw new Error('عدد الدروس غير صالح')
  if (slotCount === 0) return []
  if (lessonCount === 0) return Array.from({ length: slotCount }, () => [])

  return Array.from({ length: slotCount }, (_, slotIndex) => {
    if (slotCount >= lessonCount) {
      // عند زيادة الحصص تمتد بعض الدروس إلى حصص تالية، ومنها الدرس الأخير.
      return [Math.ceil((slotIndex + 1) * lessonCount / slotCount) - 1]
    }

    // عند زيادة الدروس تجمع كل حصة نصيبًا متتابعًا، وتُقدّم الزيادة على الحصص الأولى.
    const start = Math.ceil(slotIndex * lessonCount / slotCount)
    const end = Math.ceil((slotIndex + 1) * lessonCount / slotCount)
    return Array.from({ length: end - start }, (_, index) => start + index)
  })
}
