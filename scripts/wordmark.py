import math, sys, pathlib

W = 14.0      # 文字の太さ
T = 3.2       # 輪郭線の太さ
FW = 4.2      # 枠と # の線の太さ

def arc(cx, cy, rx, ry, a0, a1, n=48):
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]

def ellipse(cx, cy, rx, ry):
    return arc(cx, cy, rx, ry, 0, 360, 72)[:-1]

# (points, closed)
strokes = []
# t
strokes.append(([(12, 32), (12, 81)] + arc(24, 81, 12, 12, 180, 90, 16)[1:] + [(31, 93)], False))
strokes.append(([(2, 57), (29, 57)], False))
# o
strokes.append((ellipse(59, 75, 16, 18), True))
# p
strokes.append(([(95, 50), (95, 122)], False))
strokes.append((ellipse(111, 75, 16, 18), True))
# i
strokes.append(([(147, 50), (147, 100)], False))
# c
strokes.append((arc(183, 75, 16, 18, 42, 318, 56), False))
# k
strokes.append(([(213, 28), (213, 100)], False))
strokes.append(([(218, 81), (240, 51)], False))
strokes.append(([(224, 73), (242, 99)], False))
dots = [(147, 32, 9.0)]

def trim(pts, d):
    """線の両端を d だけ短くする (切り落とした端にも輪郭が残るように)"""
    def move(a, b, d):
        dx, dy = b[0] - a[0], b[1] - a[1]
        l = math.hypot(dx, dy)
        return (a[0] + dx / l * d, a[1] + dy / l * d)
    pts = list(pts)
    pts[0] = move(pts[0], pts[1], d)
    pts[-1] = move(pts[-1], pts[-2], d)
    return pts

knock = [(p if c else trim(p, T), c) for p, c in strokes]

# 枠 (左: # の入った箱、右: 閉じ括弧)
frame_left = [(-6, 46), (-66, 46), (-66, 106), (-6, 106)]
frame_right = [(236, 15), (266, 15), (266, 112), (238, 112)]
hashes = [((-38, 62), (-42, 90)), ((-27, 62), (-31, 90)), ((-49, 71), (-21, 71)), ((-51, 82), (-23, 82))]

VB = (-72, 8, 344, 120)

def d(pts, closed):
    s = "M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in pts)
    return s + (" Z" if closed else "")

def svg(ink="#1d1b26", accent="#6A46F2", bg=None):
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{VB[0]} {VB[1]} {VB[2]} {VB[3]}" width="{VB[2]*3}" height="{VB[3]*3}">']
    if bg:
        o.append(f'<rect x="{VB[0]}" y="{VB[1]}" width="{VB[2]}" height="{VB[3]}" fill="{bg}"/>')
    o.append('<defs><mask id="k" maskUnits="userSpaceOnUse">')
    o.append(f'<rect x="{VB[0]}" y="{VB[1]}" width="{VB[2]}" height="{VB[3]}" fill="white"/>')
    o.append(f'<g fill="none" stroke="black" stroke-width="{W - 2*T}" stroke-linejoin="round" stroke-linecap="butt">')
    for p, c in knock:
        o.append(f'<path d="{d(p, c)}"/>')
    o.append('</g>')
    for x, y, r in dots:
        o.append(f'<circle cx="{x}" cy="{y}" r="{r - T}" fill="black"/>')
    o.append('</mask></defs>')
    o.append(f'<g mask="url(#k)"><g fill="none" stroke="{ink}" stroke-width="{W}" stroke-linejoin="round" stroke-linecap="butt">')
    for p, c in strokes:
        o.append(f'<path d="{d(p, c)}"/>')
    o.append('</g>')
    for x, y, r in dots:
        o.append(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{ink}"/>')
    o.append('</g>')
    o.append(f'<g fill="none" stroke="{accent}" stroke-width="{FW}" stroke-linejoin="round" stroke-linecap="round">')
    o.append(f'<path d="{d(frame_left, False)}"/><path d="{d(frame_right, False)}"/>')
    for a, b in hashes:
        o.append(f'<path d="{d([a, b], False)}"/>')
    o.append('</g></svg>')
    return "\n".join(o)

def swift_pts(pts):
    return "[" + ", ".join(f"P({x:.2f}, {y:.2f})" for x, y in pts) + "]"

def swift():
    L = []
    L.append("// scripts で生成した座標 (wordmark.py)。単位は viewBox の値")
    L.append("enum WordmarkGeometry {")
    L.append("    typealias P = CGPoint")
    L.append(f"    static let box = CGRect(x: {VB[0]}, y: {VB[1]}, width: {VB[2]}, height: {VB[3]})")
    L.append(f"    static let weight: CGFloat = {W}")
    L.append(f"    static let outline: CGFloat = {T}")
    L.append(f"    static let frameWidth: CGFloat = {FW}")
    L.append("    /// 文字の芯線 (点列, 閉じるか)")
    L.append("    static let strokes: [([CGPoint], Bool)] = [")
    for p, c in strokes:
        L.append(f"        ({swift_pts(p)}, {'true' if c else 'false'}),")
    L.append("    ]")
    L.append("    /// 中を抜く線 (端を輪郭の太さだけ短くしたもの)")
    L.append("    static let knockouts: [([CGPoint], Bool)] = [")
    for p, c in knock:
        L.append(f"        ({swift_pts(p)}, {'true' if c else 'false'}),")
    L.append("    ]")
    L.append("    static let dots: [(CGPoint, CGFloat)] = [" + ", ".join(f"(P({x}, {y}), {r})" for x, y, r in dots) + "]")
    L.append("    static let frame: [[CGPoint]] = [" + swift_pts(frame_left) + ", " + swift_pts(frame_right) + "]")
    L.append("    static let hash: [[CGPoint]] = [" + ", ".join(swift_pts([a, b]) for a, b in hashes) + "]")
    L.append("}")
    return "\n".join(L)

out = pathlib.Path(sys.argv[1])
(out / "wordmark-preview.svg").write_text(svg(bg="#ffffff"), encoding="utf-8")
(out / "wordmark-dark.svg").write_text(svg(ink="#ffffff", accent="#8E73FF", bg="#111014"), encoding="utf-8")
(out / "wordmark.svg").write_text(svg(), encoding="utf-8")
(out / "WordmarkGeometry.swift.txt").write_text(swift(), encoding="utf-8")
print("ok")
