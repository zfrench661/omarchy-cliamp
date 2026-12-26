.pragma library

// Canvas 2D renderers for all 45 Cliamp visualizer presets, tuned for Omarchy's
// compact horizontal and vertical bar strips.

var FALLBACK_PRESETS = [
  "Bars", "BarsDot", "Rain", "BarsOutline", "Bricks",
  "Columns", "ClassicPeak", "Wave", "Scatter", "Flame",
  "Retro", "Pulse", "Matrix", "Binary", "Sakura",
  "Firework", "Bubbles", "Logo", "Terrain", "Scope",
  "Heartbeat", "Butterfly", "Ascii", "Firefly", "Mosaic",
  "Sand", "Geyser", "ClassicLED", "Stereo", "Mirror",
  "Omarchy", "RedSector", "YinYang", "Ethereal", "DreamWarp",
  "EmberScope", "FractalBloom", "LightSynth", "PetalStream", "ScopeForms",
  "SmokeChasers", "Transmute", "WaveSheet", "IonCloud", "None"
]

function clamp01(v) {
  return v < 0 ? 0 : (v > 1 ? 1 : v)
}

function rgba(r, g, b, a) {
  return "rgba("
    + Math.round(clamp01(r) * 255) + ","
    + Math.round(clamp01(g) * 255) + ","
    + Math.round(clamp01(b) * 255) + ","
    + clamp01(a).toFixed(3) + ")"
}

function mixCol(c1, c2, t, a) {
  var k = clamp01(t)
  return rgba(
    c1.r + (c2.r - c1.r) * k,
    c1.g + (c2.g - c1.g) * k,
    c1.b + (c2.b - c1.b) * k,
    a
  )
}

function bandAt(bars, c, cols, energy) {
  var level = 0
  if (bars && bars.length > 0 && cols > 0) {
    var idx = Math.min(bars.length - 1, Math.floor(c * bars.length / cols))
    level = Number(bars[idx] || 0)
  }
  if (energy > 0.015) return Math.max(0.08, Math.min(1.0, level * 1.15))
  return 0.12
}

function updatePeaks(state, bars, cols, energy, decay) {
  if (!state.peaks || state.peaks.length !== cols) {
    state.peaks = []
    for (var i = 0; i < cols; i++) state.peaks.push(0.12)
  }
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    if (lv >= state.peaks[c]) state.peaks[c] = lv
    else state.peaks[c] = Math.max(lv, state.peaks[c] - decay)
  }
  return state.peaks
}

function parseHexColor(val, fallback) {
  if (val && typeof val === "object" && typeof val.r === "number" && typeof val.g === "number" && typeof val.b === "number") {
    return { r: clamp01(val.r), g: clamp01(val.g), b: clamp01(val.b) }
  }
  if (typeof val === "string") {
    var s = val.trim()
    if (s.length === 7 && s.charAt(0) === "#") {
      var r = parseInt(s.slice(1, 3), 16)
      var g = parseInt(s.slice(3, 5), 16)
      var b = parseInt(s.slice(5, 7), 16)
      if (!isNaN(r) && !isNaN(g) && !isNaN(b)) {
        return { r: r / 255.0, g: g / 255.0, b: b / 255.0 }
      }
    }
  }
  return fallback
}

function palette(fg, acc, visColors) {
  if (Array.isArray(visColors) && visColors.length >= 3) {
    var low = parseHexColor(visColors[0], fg)
    var mid = parseHexColor(visColors[1], acc)
    var hi = parseHexColor(visColors[2], fg)
    var warm = {
      r: clamp01(mid.r * 0.6 + hi.r * 0.4),
      g: clamp01(mid.g * 0.6 + hi.g * 0.4),
      b: clamp01(mid.b * 0.6 + hi.b * 0.4)
    }
    return {
      fg: low,
      acc: mid,
      hi: hi,
      warm: warm,
      mid: low,
      hiCol: rgba(hi.r, hi.g, hi.b, 0.98),
      accCol: rgba(mid.r, mid.g, mid.b, 0.90),
      accSoft: rgba(mid.r, mid.g, mid.b, 0.38),
      accFaint: rgba(low.r, low.g, low.b, 0.24),
      midCol: rgba(low.r, low.g, low.b, 0.65),
      fgSoft: rgba(low.r, low.g, low.b, 0.34),
      tailCol: rgba(low.r, low.g, low.b, 0.68)
    }
  }
  var hiDef = { r: Math.min(1, fg.r * 1.08), g: Math.min(1, fg.g * 1.08), b: Math.min(1, fg.b * 1.08) }
  var warmDef = { r: Math.min(1, acc.r * 1.15), g: Math.min(1, acc.g * 0.92 + 0.08), b: Math.max(0, acc.b * 0.72) }
  var midDef = { r: (fg.r + acc.r) * 0.5, g: (fg.g + acc.g) * 0.52, b: (fg.b + acc.b) * 0.52 }
  return {
    fg: fg,
    acc: acc,
    hi: hiDef,
    warm: warmDef,
    mid: midDef,
    hiCol: rgba(hiDef.r, hiDef.g, hiDef.b, 0.96),
    accCol: rgba(acc.r, acc.g, acc.b, 0.88),
    accSoft: rgba(acc.r, acc.g, acc.b, 0.35),
    accFaint: rgba(acc.r, acc.g, acc.b, 0.16),
    midCol: rgba(midDef.r, midDef.g, midDef.b, 0.55),
    fgSoft: rgba(fg.r, fg.g, fg.b, 0.28),
    tailCol: ""
  }
}

function paintRain(ctx, w, h, cols, rows, bars, energy, frame, pal) {
  var large = w > 180
  var colPitch = w / cols
  var maxBarW = large ? Math.min(9, colPitch * 0.44) : 2.5
  var barW = Math.max(1.5, Math.min(maxBarW, colPitch * 0.52))
  var rowH = h / rows
  var tick = Math.floor(frame / 2)

  var tailCol = pal.tailCol || rgba(
    Math.min(1, (pal.fg.r + pal.acc.r) * 0.5),
    Math.min(1, (pal.fg.g + pal.acc.g) * 0.55),
    Math.min(1, (pal.fg.b + pal.acc.b) * 0.55),
    large ? 0.56 : 0.44
  )

  for (var c = 0; c < cols; c++) {
    var eff = energy > 0.015
      ? Math.max(large ? 0.42 : 0.22, bandAt(bars, c, cols, energy))
      : (large ? 0.24 : 0.16)
    var seed = (c * 7919 + 104729) >>> 0
    var speed = 1 + (seed % 2)
    var dropLen = (large ? 5 : 3) + (Math.floor(seed / 7) % 2)
    var cycleLen = rows + 2
    var offset1 = Math.floor(seed / 13) % cycleLen
    var offset2 = (offset1 + Math.floor(cycleLen / 2)) % cycleLen
    var pos1 = (Math.floor(tick / speed) + offset1) % cycleLen
    var pos2 = (Math.floor(tick / speed) + offset2) % cycleLen
    var x = c * colPitch + Math.max(0, (colPitch - barW) * 0.5)
    var drew = false

    for (var r = 0; r < rows; r++) {
      var rowNorm = (rows - 1 - r) / rows
      if (rowNorm >= eff) continue
      var d1 = pos1 - r
      var d2 = (eff > (large ? 0.35 : 0.45)) ? (pos2 - r) : -1
      var dist = (d1 >= 0 && d1 < dropLen) ? d1 : ((d2 >= 0 && d2 < dropLen) ? d2 : -1)
      var y = Math.round(r * rowH)
      if (dist === 0) {
        ctx.fillStyle = pal.hiCol
        ctx.fillRect(x, y, barW, Math.max(2, Math.ceil(rowH * 0.85)))
        drew = true
      } else if (dist === 1) {
        ctx.fillStyle = pal.accCol
        ctx.fillRect(x, y, barW, Math.max(2, Math.floor(rowH * 0.78)))
        drew = true
      } else if (dist >= 2 && dist < dropLen) {
        ctx.fillStyle = tailCol
        var fadeScale = Math.max(0.45, 1.0 - (dist - 1) * 0.15)
        var tw = Math.max(1, barW * (0.78 * fadeScale))
        ctx.fillRect(x + (barW - tw) * 0.5, y + 1, tw, Math.max(1, Math.floor(rowH * 0.62)))
        drew = true
      }
    }
    if (!drew) {
      ctx.fillStyle = pal.accFaint
      ctx.fillRect(x, Math.round((rows - 1) * rowH) + 1, barW, large ? Math.max(2, Math.min(4, rowH * 0.15)) : 1.5)
    }
  }
}

function paintBars(ctx, w, h, cols, bars, energy, pal, mode, state) {
  var pitch = w / cols
  var barW = Math.max(1.5, pitch * (mode === "Columns" ? 0.48 : 0.66))
  var peaks = (mode === "ClassicPeak" || mode === "BarsDot") ? updatePeaks(state, bars, cols, energy, 0.025) : null

  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var bh = Math.max(2, lv * (h - 2))
    var x = c * pitch + (pitch - barW) * 0.5
    var y = h - bh

    if (mode === "BarsOutline") {
      ctx.strokeStyle = mixCol(pal.acc, pal.hi, lv * 0.6, 0.9)
      ctx.lineWidth = 1
      ctx.strokeRect(Math.round(x) + 0.5, Math.round(y) + 0.5, Math.max(1.5, barW - 1), Math.max(1.5, bh - 1))
    } else if (mode === "Bricks") {
      var segH = 3
      var gap = 1.5
      var segs = Math.max(1, Math.floor(bh / (segH + gap)))
      for (var s = 0; s < segs; s++) {
        var sy = h - (s + 1) * (segH + gap) + gap
        var frac = s / Math.max(1, Math.floor(h / (segH + gap)))
        ctx.fillStyle = mixCol(pal.acc, pal.hi, frac, 0.88)
        ctx.fillRect(x, sy, barW, segH)
      }
    } else if (mode === "Retro") {
      var rSeg = 2.2
      var rGap = 1.2
      var total = Math.max(1, Math.floor(h / (rSeg + rGap)))
      var lit = Math.max(1, Math.round(lv * total))
      for (var k = 0; k < lit; k++) {
        var ry = h - (k + 1) * (rSeg + rGap) + rGap
        var t = k / Math.max(1, total - 1)
        ctx.fillStyle = t > 0.72 ? pal.hiCol : (t > 0.35 ? pal.accCol : rgba(pal.acc.r * 0.78, pal.acc.g * 0.78, pal.acc.b * 0.88, 0.78))
        ctx.fillRect(x, ry, barW, rSeg)
      }
    } else if (mode === "ClassicLED") {
      var lRows = Math.max(4, Math.floor(h / 3.5))
      var step = h / lRows
      var litRows = Math.round(lv * lRows)
      for (var lr = 0; lr < lRows; lr++) {
        var ly = h - (lr + 1) * step + 0.8
        var isLit = lr < litRows
        if (isLit) {
          ctx.fillStyle = lr >= lRows - 2 ? pal.hiCol : pal.accCol
        } else {
          ctx.fillStyle = rgba(pal.fg.r, pal.fg.g, pal.fg.b, 0.11)
        }
        ctx.fillRect(x, ly, barW, Math.max(1.5, step - 1.5))
      }
    } else if (mode === "Columns") {
      ctx.fillStyle = rgba(pal.acc.r, pal.acc.g, pal.acc.b, 0.32)
      ctx.fillRect(x, y, barW, bh)
      ctx.fillStyle = pal.accCol
      ctx.fillRect(x, y, Math.max(1, barW * 0.5), bh)
      ctx.fillStyle = pal.hiCol
      ctx.fillRect(x, y, barW, 2)
    } else {
      ctx.fillStyle = mixCol(pal.acc, pal.hi, lv * 0.35, 0.86)
      ctx.fillRect(x, y, barW, bh)
      ctx.fillStyle = pal.hiCol
      ctx.fillRect(x, y, barW, Math.min(2, bh))

      if (mode === "ClassicPeak" && peaks) {
        var py = Math.max(0.5, h - peaks[c] * (h - 2) - 2)
        ctx.fillStyle = pal.hiCol
        ctx.fillRect(x, py, barW, 1.8)
      } else if (mode === "BarsDot" && peaks) {
        var dy = Math.max(1, h - peaks[c] * (h - 3) - 2.5)
        ctx.fillStyle = pal.hiCol
        ctx.beginPath()
        ctx.arc(x + barW * 0.5, dy, Math.max(1.1, barW * 0.42), 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }
}

function paintMirror(ctx, w, h, cols, bars, energy, pal) {
  var pitch = w / cols
  var barW = Math.max(1.5, pitch * 0.62)
  var midY = h * 0.5
  ctx.fillStyle = pal.accFaint
  ctx.fillRect(0, midY - 0.5, w, 1)

  for (var c = 0; c < cols; c++) {
    var sym = Math.abs(c - (cols - 1) * 0.5) / Math.max(1, cols * 0.5)
    var src = Math.min(cols - 1, Math.floor(sym * cols))
    var lv = bandAt(bars, src, cols, energy)
    var half = Math.max(1.5, lv * (midY - 1))
    var x = c * pitch + (pitch - barW) * 0.5
    ctx.fillStyle = pal.accCol
    ctx.fillRect(x, midY - half, barW, half * 2)
    ctx.fillStyle = pal.hiCol
    ctx.fillRect(x, midY - half, barW, 1.5)
    ctx.fillRect(x, midY + half - 1.5, barW, 1.5)
  }
}

function paintStereo(ctx, w, h, cols, bars, energy, pal) {
  var cx = w * 0.5
  var rows = Math.max(3, Math.min(6, Math.floor(h / 4)))
  var rowH = (h - 2) / rows
  var barH = Math.max(1.5, rowH - 1.5)
  ctx.fillStyle = pal.fgSoft
  ctx.fillRect(cx - 0.5, 1, 1, h - 2)

  for (var r = 0; r < rows; r++) {
    var lvL = bandAt(bars, r, rows * 2, energy)
    var lvR = bandAt(bars, rows + r, rows * 2, energy)
    var lenL = Math.max(2, lvL * (cx - 3))
    var lenR = Math.max(2, lvR * (cx - 3))
    var y = 1 + r * rowH + (rowH - barH) * 0.5

    ctx.fillStyle = pal.accCol
    ctx.fillRect(cx - 2 - lenL, y, lenL, barH)
    ctx.fillRect(cx + 2, y, lenR, barH)
    ctx.fillStyle = pal.hiCol
    ctx.fillRect(cx - 2 - lenL, y, Math.min(2, lenL), barH)
    ctx.fillRect(cx + lenR, y, Math.min(2, lenR), barH)
  }
}

function paintWave(ctx, w, h, cols, bars, energy, frame, pal, filled, dual) {
  var pts = Math.max(10, cols)
  var stepX = w / (pts - 1)
  var ys = []
  for (var i = 0; i < pts; i++) {
    var lv = bandAt(bars, i, pts, energy)
    var wob = Math.sin(frame * 0.14 + i * 0.55) * (0.14 + energy * 0.25)
    ys.push(
      filled
        ? h - Math.max(2, clamp01(lv * 0.88 + wob * 0.25) * (h - 3))
        : h * 0.5 + Math.sin(frame * 0.18 + i * 0.65) * lv * (h * 0.44)
    )
  }
  if (filled) {
    ctx.beginPath()
    ctx.moveTo(0, ys[0])
    for (var fi = 1; fi < pts; fi++) ctx.lineTo(fi * stepX, ys[fi])
    ctx.lineTo(w, h)
    ctx.lineTo(0, h)
    ctx.closePath()
    ctx.fillStyle = pal.accSoft
    ctx.fill()
  }
  ctx.beginPath()
  ctx.moveTo(0, ys[0])
  for (var si = 1; si < pts; si++) ctx.lineTo(si * stepX, ys[si])
  ctx.strokeStyle = pal.hiCol
  ctx.lineWidth = 1.4
  ctx.stroke()

  if (dual) {
    ctx.beginPath()
    for (var j = 0; j < pts; j++) {
      var lv2 = bandAt(bars, pts - 1 - j, pts, energy)
      var y2 = h * 0.5 + Math.cos(frame * 0.13 + j * 0.5) * lv2 * (h * 0.36)
      if (j === 0) ctx.moveTo(0, y2)
      else ctx.lineTo(j * stepX, y2)
    }
    ctx.strokeStyle = pal.accCol
    ctx.lineWidth = 1.1
    ctx.stroke()
  }
}

function paintFlame(ctx, w, h, cols, bars, energy, frame, pal) {
  var pitch = w / cols
  var barW = Math.max(1.8, pitch * 0.72)
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var flick = 0.8 + 0.35 * Math.sin(frame * 0.35 + c * 1.7)
    var fh = Math.max(2, clamp01(lv * flick) * (h - 2))
    var x = c * pitch + (pitch - barW) * 0.5

    // Outer ember halo
    ctx.fillStyle = rgba(pal.acc.r, pal.acc.g * 0.65, pal.acc.b * 0.4, 0.35)
    ctx.fillRect(x, h - fh, barW, fh)
    // Bright mid flame
    ctx.fillStyle = pal.accCol
    ctx.fillRect(x + 0.3, h - fh * 0.72, Math.max(1, barW - 0.6), fh * 0.72)
    // Hot core at base
    ctx.fillStyle = pal.hiCol
    ctx.fillRect(x + 0.4, h - Math.max(2, fh * 0.32), Math.max(1, barW - 0.8), Math.max(2, fh * 0.32))

    // Rising spark above active tongues
    if (lv > 0.38 && ((frame + c * 5) % 9) < 4) {
      var sy = Math.max(1, h - fh - ((frame + c * 3) % 5))
      ctx.fillStyle = pal.hiCol
      ctx.fillRect(x + barW * 0.3, sy, 1.4, 1.4)
    }
  }
}

function paintScatter(ctx, w, h, cols, bars, energy, frame, pal, mode) {
  var pitch = w / cols
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var count = mode === "Firefly" ? 1 : Math.max(1, Math.round(lv * 4))
    for (var p = 0; p < count; p++) {
      var seed = (c * 37 + p * 91 + Math.floor(frame * (mode === "Firefly" ? 0.12 : 0.35)))
      var px = c * pitch + ((Math.sin(seed * 1.3) * 0.5 + 0.5) * pitch)
      var py
      if (mode === "Bubbles") {
        var rise = ((frame * (0.45 + lv * 1.2) + c * 11 + p * 7) % (h + 4))
        py = h - rise
        var rad = 1.2 + lv * 2.2
        ctx.strokeStyle = mixCol(pal.acc, pal.hi, lv, 0.82)
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.arc(px, py, rad, 0, Math.PI * 2)
        ctx.stroke()
      } else if (mode === "Sakura" || mode === "PetalStream") {
        var driftX = (c * pitch + frame * (mode === "PetalStream" ? 1.15 : 0.65) + p * 17) % (w + 6) - 3
        var driftY = mode === "PetalStream"
          ? h * 0.5 + Math.sin(driftX * 0.12 + frame * 0.08 + p) * (h * 0.36 * Math.max(0.35, lv))
          : ((frame * (0.4 + lv * 0.6) + c * 9 + p * 13) % (h + 4)) - 2
        ctx.fillStyle = p % 2 === 0 ? pal.hiCol : pal.accCol
        ctx.save()
        ctx.translate(driftX, driftY)
        ctx.rotate((frame * 0.05 + c + p) % 6.28)
        ctx.fillRect(-1.8, -0.8, 3.6, 1.6)
        ctx.restore()
      } else if (mode === "Firefly") {
        var fx = c * pitch + Math.sin(frame * 0.07 + c * 2.1) * (pitch * 0.9)
        var fy = h * 0.5 + Math.cos(frame * 0.06 + c * 1.7) * (h * 0.38)
        var glow = 0.25 + 0.75 * Math.abs(Math.sin(frame * 0.1 + c * 1.3)) * Math.max(0.3, lv)
        ctx.fillStyle = rgba(pal.acc.r, pal.acc.g, pal.acc.b, glow * 0.35)
        ctx.beginPath()
        ctx.arc(fx, fy, 2.8, 0, Math.PI * 2)
        ctx.fill()
        ctx.fillStyle = rgba(pal.hi.r, pal.hi.g, pal.hi.b, glow)
        ctx.fillRect(fx - 0.8, fy - 0.8, 1.6, 1.6)
      } else {
        py = h - 2 - (Math.abs(Math.sin(seed * 0.9)) * lv * (h - 3))
        ctx.fillStyle = p === 0 ? pal.hiCol : pal.accCol
        ctx.fillRect(px, py, 1.7, 1.7)
      }
    }
  }
}

function paintPulse(ctx, w, h, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var maxR = Math.max(w, h) * 0.55
  var rings = 4
  for (var i = 0; i < rings; i++) {
    var t = ((frame * (0.018 + energy * 0.025) + i / rings) % 1.0)
    var rx = Math.max(2, t * maxR)
    var ry = Math.max(2, t * (h * 0.48))
    ctx.strokeStyle = mixCol(pal.hi, pal.acc, t, (1 - t) * (0.4 + energy * 0.6))
    ctx.lineWidth = 1.4
    ctx.beginPath()
    ctx.ellipse(cx, cy, rx, ry, 0, 0, Math.PI * 2)
    ctx.stroke()
  }
  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.arc(cx, cy, 2 + energy * 3.5, 0, Math.PI * 2)
  ctx.fill()
}

function paintMatrixBinary(ctx, w, h, cols, rows, bars, energy, frame, pal, mode) {
  var colPitch = w / cols
  var cellW = Math.max(1.5, Math.min(2.6, colPitch * 0.6))
  var rowH = h / rows
  var tick = Math.floor(frame / 2)

  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var seed = (c * 4999 + 131) >>> 0
    var head = (tick + (seed % (rows + 4))) % (rows + 4)
    var x = c * colPitch + (colPitch - cellW) * 0.5

    for (var r = 0; r < rows; r++) {
      var y = Math.round(r * rowH)
      if (mode === "Matrix") {
        var dist = head - r
        if (dist < 0 || dist > Math.max(2, Math.round(lv * rows))) continue
        ctx.fillStyle = dist === 0
          ? pal.hiCol
          : rgba(pal.acc.r, Math.min(1, pal.acc.g * 1.15), pal.acc.b * 0.85, Math.max(0.18, 0.9 - dist * 0.16))
        ctx.fillRect(x, y, cellW, Math.max(1.5, rowH - 1))
      } else if (mode === "Binary") {
        var rowNorm = (rows - 1 - r) / rows
        if (rowNorm >= lv) continue
        var bit = ((seed + r * 17 + tick) % 2) === 0
        ctx.fillStyle = bit ? pal.hiCol : pal.accCol
        if (bit) {
          ctx.fillRect(x + cellW * 0.25, y, Math.max(1, cellW * 0.5), Math.max(1.5, rowH - 1))
        } else {
          ctx.strokeStyle = pal.accCol
          ctx.lineWidth = 0.9
          ctx.strokeRect(x + 0.3, y + 0.3, Math.max(1.2, cellW - 0.6), Math.max(1.2, rowH - 1.4))
        }
      } else {
        // Ascii density stipple
        var norm = (rows - 1 - r) / rows
        if (norm >= lv) continue
        var density = lv - norm
        ctx.fillStyle = density > 0.35 ? pal.hiCol : pal.accCol
        if (density > 0.45) {
          ctx.fillRect(x, y, cellW, Math.max(1.5, rowH - 0.8))
        } else if (density > 0.2) {
          ctx.fillRect(x, y + 0.5, cellW, 1)
          ctx.fillRect(x, y + rowH * 0.5, cellW, 1)
        } else {
          ctx.fillRect(x + cellW * 0.3, y + rowH * 0.35, 1.2, 1.2)
        }
      }
    }
  }
}

function paintFirework(ctx, w, h, cols, bars, energy, frame, pal) {
  var bursts = Math.max(2, Math.min(4, Math.floor(cols / 5)))
  for (var b = 0; b < bursts; b++) {
    var cycle = 28 + b * 7
    var age = (frame + b * 11) % cycle
    var t = age / cycle
    var bx = ((b + 0.5) / bursts) * w + Math.sin(b * 3.1 + Math.floor(frame / cycle)) * (w * 0.08)
    var lv = bandAt(bars, b * 4, cols, energy)
    var by = h * (0.25 + 0.45 * (1 - lv))
    var radius = t * (4 + lv * 9)
    var rays = 8
    ctx.fillStyle = mixCol(pal.hi, pal.acc, t, (1 - t) * 0.95)
    for (var r = 0; r < rays; r++) {
      var ang = (r / rays) * Math.PI * 2 + b * 0.4
      var px = bx + Math.cos(ang) * radius
      var py = by + Math.sin(ang) * radius * 0.72 + t * t * 3
      ctx.fillRect(px - 0.8, py - 0.8, 1.6, 1.6)
    }
  }
}

function paintHeartbeat(ctx, w, h, bars, energy, frame, pal) {
  var midY = h * 0.55
  var sweep = (frame * 2.2) % w
  var bass = bandAt(bars, 1, 10, energy)
  ctx.beginPath()
  for (var x = 0; x <= w; x += 2) {
    var d = ((x - sweep + w) % w)
    var y = midY
    if (d > w - 16) {
      var u = (d - (w - 16)) / 16
      if (u > 0.25 && u < 0.4) y = midY + 2.5 * bass
      else if (u >= 0.4 && u < 0.55) y = midY - Math.max(4, bass * (h * 0.48))
      else if (u >= 0.55 && u < 0.72) y = midY + Math.max(2.5, bass * (h * 0.28))
      else if (u >= 0.72 && u < 0.9) y = midY - 2 * bass
    }
    if (x === 0) ctx.moveTo(x, y)
    else ctx.lineTo(x, y)
  }
  ctx.strokeStyle = pal.accCol
  ctx.lineWidth = 1.3
  ctx.stroke()

  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.arc(sweep, midY, 2, 0, Math.PI * 2)
  ctx.fill()
}

function paintTerrain(ctx, w, h, cols, bars, energy, frame, pal, sheet) {
  var layers = sheet ? 4 : 2
  for (var L = 0; L < layers; L++) {
    var base = h - 2 - L * (sheet ? (h * 0.19) : 3)
    var amp = (h * (sheet ? 0.34 : 0.72)) * (1 - L * 0.16)
    var ridge = []
    for (var c = 0; c <= cols; c++) {
      var x = (c / cols) * w
      var shifted = (c + Math.floor(frame * 0.18) + L * 3) % cols
      var lv = bandAt(bars, shifted, cols, energy)
      ridge.push({ x: x, y: base - lv * amp })
    }
    if (!sheet) {
      ctx.beginPath()
      ctx.moveTo(ridge[0].x, ridge[0].y)
      for (var fi = 1; fi < ridge.length; fi++) ctx.lineTo(ridge[fi].x, ridge[fi].y)
      ctx.lineTo(w, h)
      ctx.lineTo(0, h)
      ctx.closePath()
      ctx.fillStyle = L === 0 ? pal.accSoft : rgba(pal.acc.r, pal.acc.g, pal.acc.b, 0.18)
      ctx.fill()
    }
    ctx.beginPath()
    ctx.moveTo(ridge[0].x, ridge[0].y)
    for (var si = 1; si < ridge.length; si++) ctx.lineTo(ridge[si].x, ridge[si].y)
    ctx.strokeStyle = L === 0 ? pal.hiCol : mixCol(pal.acc, pal.hi, 1 - L / layers, 0.72)
    ctx.lineWidth = L === 0 ? 1.3 : 1
    ctx.stroke()
  }
}

function paintButterfly(ctx, w, h, cols, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var flap = 0.65 + 0.35 * Math.sin(frame * 0.25)
  var half = Math.max(4, Math.floor(cols / 2))
  for (var side = -1; side <= 1; side += 2) {
    ctx.beginPath()
    ctx.moveTo(cx, cy)
    for (var i = 1; i <= half; i++) {
      var t = i / half
      var lv = bandAt(bars, i - 1, half, energy)
      var x = cx + side * t * (w * 0.46)
      var y = cy - Math.sin(t * Math.PI) * lv * flap * (h * 0.46)
      ctx.lineTo(x, y)
    }
    for (var j = half; j >= 1; j--) {
      var t2 = j / half
      var lv2 = bandAt(bars, j - 1, half, energy)
      var x2 = cx + side * t2 * (w * 0.38)
      var y2 = cy + Math.sin(t2 * Math.PI) * lv2 * flap * (h * 0.36)
      ctx.lineTo(x2, y2)
    }
    ctx.closePath()
    ctx.fillStyle = pal.accSoft
    ctx.fill()
    ctx.strokeStyle = pal.hiCol
    ctx.lineWidth = 1.1
    ctx.stroke()
  }
}

function paintLogo(ctx, w, h, cols, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var bass = bandAt(bars, 1, 8, energy)
  var r = Math.min(h * 0.4, 5 + bass * 4)

  // Wing spectrum on left and right of central emblem
  var wings = Math.max(3, Math.floor(cols / 3))
  for (var i = 0; i < wings; i++) {
    var lv = bandAt(bars, i, wings, energy)
    var bh = Math.max(2, lv * (h - 4))
    var dx = r + 3 + i * ((cx - r - 5) / Math.max(1, wings))
    ctx.fillStyle = mixCol(pal.acc, pal.hi, 1 - i / wings, 0.85)
    ctx.fillRect(cx - dx, cy - bh * 0.5, 2, bh)
    ctx.fillRect(cx + dx - 2, cy - bh * 0.5, 2, bh)
  }

  // Stylized play-triangle badge in center
  ctx.fillStyle = pal.accSoft
  ctx.strokeStyle = pal.hiCol
  ctx.lineWidth = 1.2
  ctx.beginPath()
  ctx.arc(cx, cy, r, 0, Math.PI * 2)
  ctx.fill()
  ctx.stroke()

  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.moveTo(cx - r * 0.32, cy - r * 0.44)
  ctx.lineTo(cx + r * 0.46, cy)
  ctx.lineTo(cx - r * 0.32, cy + r * 0.44)
  ctx.closePath()
  ctx.fill()
}

function paintMosaic(ctx, w, h, cols, rows, bars, energy, frame, pal) {
  var cw = w / cols
  var ch = h / rows
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    for (var r = 0; r < rows; r++) {
      var rowNorm = (rows - 1 - r) / rows
      if (rowNorm > lv + 0.1) continue
      var checker = ((c + r + Math.floor(frame / 6)) % 2) === 0
      var alpha = clamp01(0.25 + (lv - rowNorm + 0.25) * 0.9)
      ctx.fillStyle = checker ? rgba(pal.hi.r, pal.hi.g, pal.hi.b, alpha) : rgba(pal.acc.r, pal.acc.g, pal.acc.b, alpha)
      ctx.fillRect(c * cw + 0.5, r * ch + 0.5, Math.max(1, cw - 1), Math.max(1, ch - 1))
    }
  }
}

function paintSand(ctx, w, h, cols, bars, energy, frame, pal) {
  var pitch = w / cols
  // Settled undulating sand dune
  ctx.beginPath()
  ctx.moveTo(0, h)
  for (var c = 0; c <= cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var dune = (0.25 + 0.55 * lv + 0.1 * Math.sin(c * 0.6 + frame * 0.08)) * (h - 3)
    ctx.lineTo(c * pitch, h - dune)
  }
  ctx.lineTo(w, h)
  ctx.closePath()
  ctx.fillStyle = pal.accSoft
  ctx.fill()

  // Falling grains
  for (var g = 0; g < cols; g++) {
    var gLv = bandAt(bars, g, cols, energy)
    var gy = ((frame * (0.7 + gLv * 1.4) + g * 13) % h)
    ctx.fillStyle = g % 3 === 0 ? pal.hiCol : pal.accCol
    ctx.fillRect(g * pitch + pitch * 0.35, gy, 1.5, 1.5)
  }
}

function paintGeyser(ctx, w, h, cols, bars, energy, frame, pal) {
  var jets = Math.max(2, Math.min(5, Math.floor(cols / 4)))
  for (var j = 0; j < jets; j++) {
    var x = ((j + 0.5) / jets) * w
    var lv = bandAt(bars, j, jets, energy)
    var plumeH = Math.max(3, lv * (h - 2))
    ctx.fillStyle = pal.accCol
    ctx.fillRect(x - 1, h - plumeH, 2, plumeH)
    ctx.fillStyle = pal.hiCol
    ctx.fillRect(x - 1.5, h - plumeH, 3, 2)

    // Arcing spray droplets
    for (var s = -2; s <= 2; s++) {
      if (s === 0) continue
      var t = ((frame * 0.12 + j * 0.4 + Math.abs(s) * 0.2) % 1.0)
      var sx = x + s * t * 6
      var sy = (h - plumeH) - Math.sin(t * Math.PI) * 3 + t * t * (plumeH * 0.7)
      ctx.fillStyle = rgba(pal.hi.r, pal.hi.g, pal.hi.b, 1 - t)
      ctx.fillRect(sx, sy, 1.3, 1.3)
    }
  }
}

function paintOmarchy(ctx, w, h, cols, bars, energy, frame, pal) {
  var pitch = w / cols
  var barW = Math.max(1.5, pitch * 0.56)
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var bh = Math.max(2, lv * (h - 4))
    var x = c * pitch + (pitch - barW) * 0.5
    var y = h - bh
    ctx.fillStyle = pal.accCol
    ctx.fillRect(x, y + 1.5, barW, Math.max(1, bh - 1.5))
    // Crisp diamond crown at each peak
    ctx.fillStyle = pal.hiCol
    ctx.beginPath()
    ctx.moveTo(x + barW * 0.5, y - 1)
    ctx.lineTo(x + barW + 0.5, y + 1)
    ctx.lineTo(x + barW * 0.5, y + 3)
    ctx.lineTo(x - 0.5, y + 1)
    ctx.closePath()
    ctx.fill()
  }
}

function paintRedSector(ctx, w, h, bars, energy, frame, pal) {
  var bands = 4
  for (var b = 0; b < bands; b++) {
    var lv = bandAt(bars, b, bands, energy)
    var y = h * 0.5 + Math.sin(frame * 0.1 + b * 1.4) * (h * 0.36)
    var thick = 2 + lv * 3
    ctx.fillStyle = b === 0 ? pal.hiCol : mixCol(pal.acc, pal.warm, b / bands, 0.78)
    ctx.fillRect(0, y - thick * 0.5, w, thick)
  }
}

function paintYinYang(ctx, w, h, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var r = Math.max(4, Math.min(h * 0.44, 10))
  var ang = frame * (0.06 + energy * 0.1)

  // Balanced side waves
  paintWave(ctx, w, h, 14, bars, energy * 0.7, frame, pal, false, false)

  ctx.save()
  ctx.translate(cx, cy)
  ctx.rotate(ang)
  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.arc(0, 0, r, -Math.PI * 0.5, Math.PI * 0.5)
  ctx.fill()
  ctx.fillStyle = pal.accCol
  ctx.beginPath()
  ctx.arc(0, 0, r, Math.PI * 0.5, Math.PI * 1.5)
  ctx.fill()
  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.arc(0, -r * 0.5, r * 0.5, 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = pal.accCol
  ctx.beginPath()
  ctx.arc(0, r * 0.5, r * 0.5, 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = pal.accCol
  ctx.beginPath()
  ctx.arc(0, -r * 0.5, Math.max(1, r * 0.18), 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = pal.hiCol
  ctx.beginPath()
  ctx.arc(0, r * 0.5, Math.max(1, r * 0.18), 0, Math.PI * 2)
  ctx.fill()
  ctx.restore()
}

function paintEthereal(ctx, w, h, cols, bars, energy, frame, pal) {
  var ribbons = 3
  for (var r = 0; r < ribbons; r++) {
    ctx.beginPath()
    for (var i = 0; i <= cols; i++) {
      var x = (i / cols) * w
      var lv = bandAt(bars, i, cols, energy)
      var y = h * 0.5 + Math.sin(frame * 0.08 + i * 0.45 + r * 1.8) * (h * 0.36) * Math.max(0.28, lv)
      if (i === 0) ctx.moveTo(x, y)
      else ctx.lineTo(x, y)
    }
    ctx.strokeStyle = r === 0 ? pal.hiCol : rgba(pal.acc.r, pal.acc.g, pal.acc.b, 0.65 - r * 0.18)
    ctx.lineWidth = r === 0 ? 1.5 : 1.1
    ctx.stroke()
  }
}

function paintDreamWarp(ctx, w, h, cols, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var stars = Math.max(10, cols)
  for (var s = 0; s < stars; s++) {
    var ang = (s / stars) * Math.PI * 2 + 0.3
    var lv = bandAt(bars, s, stars, energy)
    var t = ((frame * (0.03 + energy * 0.04) + (s * 0.17)) % 1.0)
    var r1 = t * Math.max(w, h) * 0.52
    var r2 = r1 + 2.5 + lv * 5
    ctx.strokeStyle = mixCol(pal.acc, pal.hi, t, t * 0.95)
    ctx.lineWidth = 1.1
    ctx.beginPath()
    ctx.moveTo(cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1 * (h / Math.max(1, w)))
    ctx.lineTo(cx + Math.cos(ang) * r2, cy + Math.sin(ang) * r2 * (h / Math.max(1, w)))
    ctx.stroke()
  }
}

function paintEmberScope(ctx, w, h, cols, bars, energy, frame, pal) {
  paintWave(ctx, w, h, cols, bars, energy, frame, pal, false, false)
  for (var c = 0; c < cols; c += 2) {
    var lv = bandAt(bars, c, cols, energy)
    if (lv < 0.25) continue
    var x = (c / cols) * w
    var rise = ((frame * 0.5 + c * 5) % (h * 0.6))
    var y = h * 0.5 - rise
    ctx.fillStyle = rgba(pal.hi.r, pal.hi.g, pal.hi.b, Math.max(0.15, 1 - rise / (h * 0.6)))
    ctx.fillRect(x, y, 1.5, 1.5)
  }
}

function paintFractalBloom(ctx, w, h, bars, energy, frame, pal) {
  var cx = w * 0.5
  var bass = bandAt(bars, 1, 8, energy)
  var mid = bandAt(bars, 4, 8, energy)
  var spread = 0.45 + mid * 0.65
  var trunk = Math.max(3, (h * 0.38) * Math.max(0.35, bass))

  function branch(x, y, len, ang, depth) {
    if (depth <= 0 || len < 2) return
    var x2 = x + Math.cos(ang) * len
    var y2 = y + Math.sin(ang) * len
    ctx.strokeStyle = depth === 1 ? pal.hiCol : pal.accCol
    ctx.lineWidth = depth === 3 ? 1.5 : 1
    ctx.beginPath()
    ctx.moveTo(x, y)
    ctx.lineTo(x2, y2)
    ctx.stroke()
    branch(x2, y2, len * 0.72, ang - spread, depth - 1)
    branch(x2, y2, len * 0.72, ang + spread, depth - 1)
  }

  var sway = Math.sin(frame * 0.06) * 0.12
  branch(cx, h - 1, trunk, -Math.PI * 0.5 + sway, 3)
}

function paintLightSynth(ctx, w, h, bars, energy, frame, pal) {
  var beams = 5
  for (var i = 0; i < beams; i++) {
    var lv = bandAt(bars, i, beams, energy)
    var tx = (i + 0.5) / beams * w + Math.sin(frame * 0.1 + i) * 6
    var ty = h - Math.max(3, lv * (h - 1))
    ctx.strokeStyle = i % 2 === 0 ? pal.hiCol : pal.accCol
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(i < beams * 0.5 ? 1 : w - 1, h - 1)
    ctx.lineTo(tx, ty)
    ctx.stroke()
    ctx.fillStyle = pal.hiCol
    ctx.fillRect(tx - 1, ty - 1, 2, 2)
  }
}

function paintScopeForms(ctx, w, h, bars, energy, frame, pal) {
  var cx = w * 0.5
  var cy = h * 0.5
  var rx = Math.min(w * 0.44, 24)
  var ry = h * 0.42
  var a = 2
  var b = 3
  var delta = frame * 0.05
  ctx.beginPath()
  for (var i = 0; i <= 36; i++) {
    var t = (i / 36) * Math.PI * 2
    var lv = 0.55 + 0.45 * bandAt(bars, i % 10, 10, energy)
    var x = cx + Math.sin(a * t + delta) * rx * lv
    var y = cy + Math.sin(b * t) * ry * lv
    if (i === 0) ctx.moveTo(x, y)
    else ctx.lineTo(x, y)
  }
  ctx.strokeStyle = pal.hiCol
  ctx.lineWidth = 1.2
  ctx.stroke()
}

function paintSmokeChasers(ctx, w, h, cols, bars, energy, frame, pal) {
  var puffs = Math.max(5, Math.floor(cols * 0.6))
  for (var i = 0; i < puffs; i++) {
    var lv = bandAt(bars, i, puffs, energy)
    var t = ((frame * 0.025 + i / puffs) % 1.0)
    var px = ((i / puffs) * w + t * 14) % w
    var py = h - t * (h - 2)
    var rad = 2 + t * (2.5 + lv * 3.5)
    ctx.fillStyle = rgba(pal.acc.r, pal.acc.g, pal.acc.b, (1 - t) * (0.28 + lv * 0.42))
    ctx.beginPath()
    ctx.arc(px, py, rad, 0, Math.PI * 2)
    ctx.fill()
  }
}

function paintTransmute(ctx, w, h, cols, bars, energy, frame, pal) {
  var morph = (Math.sin(frame * 0.04) + 1) * 0.5
  var pitch = w / cols
  for (var c = 0; c < cols; c++) {
    var lv = bandAt(bars, c, cols, energy)
    var bh = Math.max(2, lv * (h - 3))
    var cx = c * pitch + pitch * 0.5
    var cy = h - bh * 0.5 - 1
    var rx = Math.max(1.2, pitch * 0.38)
    var ry = Math.max(1.5, bh * 0.5)
    ctx.fillStyle = mixCol(pal.acc, pal.hi, morph * lv, 0.85)
    if (morph < 0.5) {
      ctx.fillRect(cx - rx, h - bh, rx * 2, bh)
    } else {
      ctx.beginPath()
      ctx.moveTo(cx, cy - ry)
      ctx.lineTo(cx + rx, cy)
      ctx.lineTo(cx, cy + ry)
      ctx.lineTo(cx - rx, cy)
      ctx.closePath()
      ctx.fill()
    }
  }
}

function paintIonCloud(ctx, w, h, cols, bars, energy, frame, pal) {
  var nodes = Math.max(5, Math.min(9, Math.floor(cols * 0.45)))
  var pts = []
  for (var i = 0; i < nodes; i++) {
    var lv = bandAt(bars, i, nodes, energy)
    var nx = ((i + 0.5) / nodes) * w + Math.sin(frame * 0.08 + i * 2.1) * 3
    var ny = h * 0.5 + Math.cos(frame * 0.09 + i * 1.7) * (h * 0.36 * Math.max(0.3, lv))
    pts.push({ x: nx, y: ny, lv: lv })
  }
  ctx.strokeStyle = rgba(pal.acc.r, pal.acc.g, pal.acc.b, 0.48 + energy * 0.45)
  ctx.lineWidth = 1
  for (var a = 0; a < pts.length - 1; a++) {
    ctx.beginPath()
    ctx.moveTo(pts[a].x, pts[a].y)
    var mx = (pts[a].x + pts[a + 1].x) * 0.5
    var my = (pts[a].y + pts[a + 1].y) * 0.5 + Math.sin(frame * 0.5 + a * 3) * (energy * 4)
    ctx.lineTo(mx, my)
    ctx.lineTo(pts[a + 1].x, pts[a + 1].y)
    ctx.stroke()
  }
  for (var p = 0; p < pts.length; p++) {
    ctx.fillStyle = pal.hiCol
    ctx.beginPath()
    ctx.arc(pts[p].x, pts[p].y, 1.3 + pts[p].lv * 1.4, 0, Math.PI * 2)
    ctx.fill()
  }
}

function paintNone(ctx, w, h, pal) {
  var cy = h * 0.5
  ctx.fillStyle = pal.fgSoft
  ctx.fillRect(2, cy - 0.5, Math.max(2, w - 4), 1)
  ctx.fillStyle = pal.accSoft
  ctx.beginPath()
  ctx.arc(w * 0.5, cy, 2, 0, Math.PI * 2)
  ctx.fill()
}

function paint(preset, ctx, w, h, cols, rows, bars, energy, frame, fg, acc, state, visColors) {
  ctx.clearRect(0, 0, w, h)
  if (cols <= 0 || rows <= 0 || w <= 0 || h <= 0) return

  var pal = palette(fg, acc, visColors)
  var name = String(preset || "Rain")
  var st = state || ({})

  switch (name) {
    case "None":
      paintNone(ctx, w, h, pal)
      return
    case "Rain":
      paintRain(ctx, w, h, cols, rows, bars, energy, frame, pal)
      return
    case "Bars":
    case "BarsDot":
    case "BarsOutline":
    case "Bricks":
    case "Columns":
    case "ClassicPeak":
    case "Retro":
    case "ClassicLED":
      paintBars(ctx, w, h, cols, bars, energy, pal, name, st)
      return
    case "Mirror":
      paintMirror(ctx, w, h, cols, bars, energy, pal)
      return
    case "Stereo":
      paintStereo(ctx, w, h, cols, bars, energy, pal)
      return
    case "Wave":
      paintWave(ctx, w, h, cols, bars, energy, frame, pal, true, false)
      return
    case "Scope":
      paintWave(ctx, w, h, cols, bars, energy, frame, pal, false, true)
      return
    case "Flame":
      paintFlame(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Scatter":
    case "Bubbles":
    case "Sakura":
    case "PetalStream":
    case "Firefly":
      paintScatter(ctx, w, h, cols, bars, energy, frame, pal, name)
      return
    case "Pulse":
      paintPulse(ctx, w, h, bars, energy, frame, pal)
      return
    case "Matrix":
    case "Binary":
    case "Ascii":
      paintMatrixBinary(ctx, w, h, cols, rows, bars, energy, frame, pal, name)
      return
    case "Firework":
      paintFirework(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Heartbeat":
      paintHeartbeat(ctx, w, h, bars, energy, frame, pal)
      return
    case "Terrain":
      paintTerrain(ctx, w, h, cols, bars, energy, frame, pal, false)
      return
    case "WaveSheet":
      paintTerrain(ctx, w, h, cols, bars, energy, frame, pal, true)
      return
    case "Butterfly":
      paintButterfly(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Logo":
      paintLogo(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Mosaic":
      paintMosaic(ctx, w, h, cols, rows, bars, energy, frame, pal)
      return
    case "Sand":
      paintSand(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Geyser":
      paintGeyser(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Omarchy":
      paintOmarchy(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "RedSector":
      paintRedSector(ctx, w, h, bars, energy, frame, pal)
      return
    case "YinYang":
      paintYinYang(ctx, w, h, bars, energy, frame, pal)
      return
    case "Ethereal":
      paintEthereal(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "DreamWarp":
      paintDreamWarp(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "EmberScope":
      paintEmberScope(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "FractalBloom":
      paintFractalBloom(ctx, w, h, bars, energy, frame, pal)
      return
    case "LightSynth":
      paintLightSynth(ctx, w, h, bars, energy, frame, pal)
      return
    case "ScopeForms":
      paintScopeForms(ctx, w, h, bars, energy, frame, pal)
      return
    case "SmokeChasers":
      paintSmokeChasers(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "Transmute":
      paintTransmute(ctx, w, h, cols, bars, energy, frame, pal)
      return
    case "IonCloud":
      paintIonCloud(ctx, w, h, cols, bars, energy, frame, pal)
      return
    default:
      paintRain(ctx, w, h, cols, rows, bars, energy, frame, pal)
  }
}
