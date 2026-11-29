/// <reference lib="dom" />
import { beforeEach, describe, expect, it, vi } from 'vitest'

const mocks = vi.hoisted(() => {
  const pdfs: Array<Record<string, ReturnType<typeof vi.fn>>> = []
  const zips: Array<{ files: Map<string, unknown>; generateAsync: ReturnType<typeof vi.fn> }> = []
  const canvas = {
    width: 1000,
    height: 500,
    toDataURL: vi.fn(() => 'data:image/png;base64,AAAA'),
  }
  return { pdfs, zips, canvas }
})

vi.mock('html2canvas-pro', () => ({ default: vi.fn(async () => mocks.canvas) }))
vi.mock('jspdf', () => ({
  jsPDF: class {
    setProperties = vi.fn()
    addPage = vi.fn()
    addImage = vi.fn()
    link = vi.fn()
    save = vi.fn()
    setPage = vi.fn()
    getNumberOfPages = vi.fn(() => 1)
    output = vi.fn(() => new ArrayBuffer(8))
    constructor() { mocks.pdfs.push(this as unknown as Record<string, ReturnType<typeof vi.fn>>) }
  },
}))
vi.mock('jszip', () => ({
  default: class {
    files = new Map<string, unknown>()
    file = vi.fn((name: string, value: unknown) => { this.files.set(name, value) })
    generateAsync = vi.fn(async () => new Blob(['zip']))
    constructor() { mocks.zips.push(this) }
  },
}))

import { exportPlanPdf } from '../src/lib/schoolPlanExport'

function makeElement(): HTMLElement {
  const link = {
    getBoundingClientRect: () => ({ left: 100, top: 400, width: 300, height: 30 }),
  }
  return {
    scrollWidth: 1000,
    scrollHeight: 500,
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 1000, height: 500 }),
    querySelector: () => link,
  } as unknown as HTMLElement
}

beforeEach(() => {
  mocks.pdfs.length = 0
  mocks.zips.length = 0
  Object.assign(globalThis, {
    document: {
      fonts: { ready: Promise.resolve() },
      createElement: () => ({ click: vi.fn(), remove: vi.fn(), style: {} }),
      body: { appendChild: vi.fn() },
      documentElement: { scrollWidth: 1200 },
    },
  })
  Object.assign(URL, {
    createObjectURL: vi.fn(() => 'blob:test'),
    revokeObjectURL: vi.fn(),
  })
})

describe('روابط ملفات الخطة', () => {
  it('يضيف رابط URI فعليًا إلى PDF المجمع في موضع رابط التذييل', async () => {
    await exportPlanPdf([{ element: makeElement(), filename: 'خطة-اختبار' }], {
      combined: true,
      zipName: 'خطة-اختبار.pdf',
    })
    expect(mocks.pdfs).toHaveLength(1)
    expect(mocks.pdfs[0].link).toHaveBeenCalledOnce()
    expect(mocks.pdfs[0].link).toHaveBeenCalledWith(
      expect.any(Number), expect.any(Number), expect.any(Number), expect.any(Number),
      { url: 'https://www.namthaja.app' },
    )
    expect(mocks.pdfs[0].setProperties).toHaveBeenCalledWith({ title: 'خطة-اختبار.pdf' })
    expect(mocks.pdfs[0].save).toHaveBeenCalledWith('خطة-اختبار.pdf')
  })

  it('ينشئ PDF مستقلًا برابط فعلي لكل خطة داخل ZIP', async () => {
    await exportPlanPdf([
      { element: makeElement(), filename: 'خطة-أولى' },
      { element: makeElement(), filename: 'خطة-ثانية' },
    ], { combined: false, zipName: 'الخطط.zip' })
    expect(mocks.pdfs).toHaveLength(2)
    expect(mocks.pdfs.every((pdf) => pdf.link.mock.calls.length === 1)).toBe(true)
    expect(mocks.zips).toHaveLength(1)
    expect([...mocks.zips[0].files.keys()]).toEqual(['خطة-أولى.pdf', 'خطة-ثانية.pdf'])
  })
})
