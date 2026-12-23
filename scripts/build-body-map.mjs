// Convertit la planche anatomique de la webapp (tracés SVG compacts) en Swift : commandes absolues M, L, C, Z seulement.
// node scripts/build-body-map.mjs   (lit docs/redesign/seance/body.js, écrit Fadio/Workout/BodyMapPaths.swift)
import fs from 'node:fs'
const src = fs.readFileSync('docs/redesign/seance/body.js', 'utf8')
const { FRONT, BACK } = new Function(src + '\nreturn {FRONT: BODY_FRONT, BACK: BODY_BACK}')()
const licence = src.slice(src.indexOf('/*') + 2, src.indexOf('*/')).trim()
const count = { m: 2, l: 2, h: 1, v: 1, c: 6, s: 4, q: 4, t: 2, a: 7, z: 0 }
function tokens(d) {
  const out = []; let i = 0, cmd = null
  const skip = () => { while (i < d.length && /[\s,]/.test(d[i])) i++ }
  const num = () => { skip(); const m = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?/i.exec(d.slice(i)); if (!m) throw Error('nombre ' + d.slice(i, i + 20)); i += m[0].length; return +m[0] }
  const flag = () => { skip(); return +d[i++] }
  while (skip(), i < d.length) {
    if (/[a-z]/i.test(d[i])) cmd = d[i++]; else if (cmd === 'M') cmd = 'L'; else if (cmd === 'm') cmd = 'l'
    const n = count[cmd.toLowerCase()], a = []
    for (let k = 0; k < n; k++) a.push(cmd.toLowerCase() === 'a' && (k === 3 || k === 4) ? flag() : num())
    out.push([cmd, a])
  }
  return out
}
function arc(x1, y1, rx, ry, phi, fa, fs, x2, y2) {
  if (!rx || !ry) return [['L', [x2, y2]]]
  const p = phi * Math.PI / 180, c = Math.cos(p), s = Math.sin(p)
  const dx = (x1 - x2) / 2, dy = (y1 - y2) / 2, xp = c * dx + s * dy, yp = -s * dx + c * dy
  rx = Math.abs(rx); ry = Math.abs(ry)
  const l = xp * xp / rx / rx + yp * yp / ry / ry; if (l > 1) { rx *= Math.sqrt(l); ry *= Math.sqrt(l) }
  const k = (fa === fs ? -1 : 1) * Math.sqrt(Math.max(0, (rx * rx * ry * ry - rx * rx * yp * yp - ry * ry * xp * xp) / (rx * rx * yp * yp + ry * ry * xp * xp)))
  const cxp = k * rx * yp / ry, cyp = -k * ry * xp / rx, cx = c * cxp - s * cyp + (x1 + x2) / 2, cy = s * cxp + c * cyp + (y1 + y2) / 2
  const t1 = Math.atan2((yp - cyp) / ry, (xp - cxp) / rx); let dt = Math.atan2((-yp - cyp) / ry, (-xp - cxp) / rx) - t1
  if (fs && dt < 0) dt += 2 * Math.PI; if (!fs && dt > 0) dt -= 2 * Math.PI
  const n = Math.max(1, Math.ceil(Math.abs(dt) / (Math.PI / 2))), e = dt / n, h = 4 / 3 * Math.tan(e / 4), out = []
  const at = (u, v) => [c * rx * u - s * ry * v + cx, s * rx * u + c * ry * v + cy]
  for (let i = 0; i < n; i++) {
    const a = t1 + i * e, b = a + e
    out.push(['C', [...at(Math.cos(a) - h * Math.sin(a), Math.sin(a) + h * Math.cos(a)), ...at(Math.cos(b) + h * Math.sin(b), Math.sin(b) - h * Math.cos(b)), ...at(Math.cos(b), Math.sin(b))]])
  }
  return out
}
export function absolute(d) {
  let x = 0, y = 0, sx = 0, sy = 0, pc = null, pq = null; const out = []
  for (const [cmd, raw] of tokens(d)) {
    const rel = cmd === cmd.toLowerCase(), C = cmd.toUpperCase(), a = raw.slice()
    if (rel && C !== 'A' && C !== 'H' && C !== 'V') for (let i = 0; i < a.length; i += 2) { a[i] += x; a[i + 1] += y }
    if (rel && C === 'H') a[0] += x; if (rel && C === 'V') a[0] += y; if (rel && C === 'A') { a[5] += x; a[6] += y }
    let nc = null, nq = null
    const quad = (qx, qy, ex, ey) => { out.push(['C', [x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y), ex + 2 / 3 * (qx - ex), ey + 2 / 3 * (qy - ey), ex, ey]]); nq = [qx, qy]; x = ex; y = ey }
    if (C === 'M') { out.push(['M', a]); [x, y] = a; sx = x; sy = y }
    else if (C === 'L') { out.push(['L', a]); [x, y] = a }
    else if (C === 'H') { x = a[0]; out.push(['L', [x, y]]) }
    else if (C === 'V') { y = a[0]; out.push(['L', [x, y]]) }
    else if (C === 'C') { out.push(['C', a]); nc = [a[2], a[3]]; x = a[4]; y = a[5] }
    else if (C === 'S') { const f = pc ? [2 * x - pc[0], 2 * y - pc[1]] : [x, y]; out.push(['C', [...f, ...a]]); nc = [a[0], a[1]]; x = a[2]; y = a[3] }
    else if (C === 'Q') quad(...a)
    else if (C === 'T') { const f = pq ? [2 * x - pq[0], 2 * y - pq[1]] : [x, y]; quad(...f, ...a) }
    else if (C === 'A') { out.push(...arc(x, y, ...a)); x = a[5]; y = a[6] }
    else if (C === 'Z') { out.push(['Z', []]); x = sx; y = sy }
    pc = nc; pq = nq
  }
  return out.map(([c, v]) => [c, ...v.map(n => { if (!Number.isFinite(n)) throw Error(d); return +n.toFixed(1) })].join(' ')).join(' ')
}
const side = rows => rows.map(([slug, paths]) => `        ("${slug}", [\n${paths.map(p => `            "${absolute(p)}",`).join('\n')}\n        ]),`).join('\n')
fs.writeFileSync('Fadio/Workout/BodyMapPaths.swift', `// Fichier généré par scripts/build-body-map.mjs. Ne pas modifier à la main.
// Planche anatomique : tracés de MuscleMapJS (© 2026 Abdofallah), porté du MuscleMap SwiftUI SDK (© Melih Çolpan), licence MIT.

/// Les tracés du mannequin, dans le repère « 0 95 1445 1285 » : de face à gauche, de dos à droite.
enum BodyMapPaths {
    static let front: [(slug: String, paths: [String])] = [
${side(FRONT)}
    ]

    static let back: [(slug: String, paths: [String])] = [
${side(BACK)}
    ]

    /// La licence des tracés, montrée dans À propos.
    static let licence = """
${licence.split('\n').map(l => '    ' + l.trimEnd()).join('\n').replace(/^ +$/gm, '')}
    """
}
`)
