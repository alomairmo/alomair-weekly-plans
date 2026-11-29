const STAGES = [
  { pattern: /ابتدائ/u, suffix: 'الابتدائية' },
  { pattern: /متوسط/u, suffix: 'المتوسطة' },
  { pattern: /ثانو/u, suffix: 'الثانوية' },
] as const

function normalize(value: string): string {
  return value.normalize('NFKC').replace(/[ً-ٟ]/g, '').trim()
}

export function stageSuffix(stage: string): string | null {
  const normalized = normalize(stage)
  return STAGES.find((item) => item.pattern.test(normalized))?.suffix ?? null
}

export function officialSchoolName(baseName: string, stages: string[]): string {
  let name = normalize(baseName)
  const suffixes = STAGES.map((item) => item.suffix)
  let changed = true
  while (changed) {
    changed = false
    for (const suffix of suffixes) {
      if (name.endsWith(` ${suffix}`)) {
        name = name.slice(0, -(suffix.length + 1)).trim()
        changed = true
      }
    }
  }

  const planSuffixes = [...new Set(stages.map(stageSuffix).filter((item): item is string => Boolean(item)))]
  return planSuffixes.length ? `${name} ${planSuffixes.join(' و')}` : name
}

export function educationAdministrationLabel(value: string | null): string {
  const name = normalize(value ?? '')
  if (!name) return ''
  return /^إدارة\s+تعليم\s/u.test(name) ? name : `إدارة تعليم ${name}`
}
