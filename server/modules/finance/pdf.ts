import fontkit from '@pdf-lib/fontkit'
import { PDFDocument, rgb, type PDFFont } from 'pdf-lib'

export interface FinanceDocument {
  title: string
  number: string
  metadata: readonly (readonly [string, string])[]
  items: readonly (readonly [string, string])[]
  total: string
  body?: string
  issuedAt?: string
}

const black = rgb(0.08, 0.17, 0.15)
const muted = rgb(0.25, 0.35, 0.31)
const dimensions: [number, number] = [595.28, 841.89]
const left = 48
const width = dimensions[0] - 2 * left

export async function renderFinancePdf(
  data: FinanceDocument,
  fontFiles: Uint8Array[],
) {
  const pdf = await PDFDocument.create()
  pdf.registerFontkit(fontkit)
  const fonts = await Promise.all(
    fontFiles.map(async (bytes) => {
      const font = await pdf.embedFont(bytes, { subset: true })
      return { font, glyphs: new Set(font.getCharacterSet()) }
    }),
  )
  const primary = fonts[0]
  if (!primary) throw new Error('Finance document font is missing.')
  function chunks(value: string) {
    const segments: { font: PDFFont; text: string }[] = []
    for (const char of value.normalize('NFC')) {
      const code = char.codePointAt(0) ?? 32
      const matching = fonts.find((item) => item.glyphs.has(code))
      const font = matching?.font ?? primary!.font
      const text = matching ? char : '?'
      const last = segments.at(-1)
      if (last?.font === font) last.text += text
      else segments.push({ font, text })
    }
    return segments
  }
  function measure(value: string, size: number) {
    return chunks(value).reduce(
      (total, part) => total + part.font.widthOfTextAtSize(part.text, size),
      0,
    )
  }
  let page = pdf.addPage(dimensions)
  let y = 0
  function draw(
    value: string,
    x: number,
    top: number,
    size: number,
    color = black,
  ) {
    for (const part of chunks(value)) {
      page.drawText(part.text, { x, y: top, size, font: part.font, color })
      x += part.font.widthOfTextAtSize(part.text, size)
    }
  }
  function heading() {
    draw('HALL 7', left, 784, 13, muted)
    draw(data.title, left, 747, 26)
    draw(data.number, left, 720, 12, muted)
    page.drawLine({
      start: { x: left, y: 704 },
      end: { x: left + width, y: 704 },
      thickness: 0.6,
      color: muted,
    })
    y = 677
  }
  function room(height: number) {
    if (y - height >= 50) return
    page = pdf.addPage(dimensions)
    heading()
  }
  function wrapped(value: string, size: number, available: number) {
    const lines: string[] = []
    let line = ''
    for (const char of value.replace(/\s+/g, ' ').trim()) {
      if (line && measure(line + char, size) > available) {
        const split = line.lastIndexOf(' ')
        if (split > 0) {
          lines.push(line.slice(0, split))
          line = line.slice(split + 1)
        } else {
          lines.push(line)
          line = ''
        }
      }
      line += char
    }
    if (line) lines.push(line)
    return lines
  }
  heading()
  for (const [label, value] of data.metadata) {
    const lines = wrapped(value, 11, width - 125)
    room(Math.max(1, lines.length) * 16)
    draw(label, left, y, 10, muted)
    for (const line of lines) {
      draw(line, left + 125, y, 11)
      y -= 16
    }
    if (!lines.length) y -= 16
    y -= 4
  }
  y -= 20
  for (const [description, amount] of data.items) {
    const lines = wrapped(description, 11, width - 150)
    room(lines.length * 17 + 13)
    draw(amount, left + width - measure(amount, 11), y, 11)
    for (const line of lines) {
      draw(line, left, y, 11)
      y -= 17
    }
    page.drawLine({
      start: { x: left, y: y + 5 },
      end: { x: left + width, y: y + 5 },
      thickness: 0.3,
      color: muted,
    })
    y -= 12
  }
  if (data.body !== undefined) {
    for (const paragraph of data.body.split(/\r?\n/)) {
      const lines = wrapped(paragraph, 11, width)
      if (!lines.length) {
        room(17)
        y -= 17
      }
      for (const line of lines) {
        room(17)
        draw(line, left, y, 11)
        y -= 17
      }
    }
  } else {
    room(38)
    draw('Total', left, y - 8, 14)
    draw(data.total, left + width - measure(data.total, 14), y - 8, 14)
  }
  pdf.setTitle(data.title + ' ' + data.number)
  pdf.setCreator('Hall 7 ERP')
  if (data.issuedAt) {
    const issued = new Date(data.issuedAt)
    pdf.setCreationDate(issued)
    pdf.setModificationDate(issued)
  }
  return pdf.save()
}
