"""タイトル、字幕、大きなラベル。できあがったコマの上に描く。"""
import glob
import math
import random

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageFont

W, H = 1080, 1920
# 映像を置く位置 (上端, 高さ)。safe は、アプリのボタンや説明文が重なる所を避ける。
LAYOUTS = {"safe": (400, 1200), "full": (0, 1920)}
MIDDLE = 470        # 右のボタンを避けて、文字は少し左に置く
NO_START = "、。，．！？!?…ー〜ぁぃぅぇぉっゃゅょァィゥェォッャュョ」』）)・"


def font(size, weight="Black"):
    for w in (weight, "Bold", "Regular"):
        hits = glob.glob(f"/usr/share/fonts/**/NotoSansCJK-{w}.ttc", recursive=True)
        if hits:
            return ImageFont.truetype(hits[0], size, index=0)
    raise SystemExit("日本語フォントがありません。setup.sh を先に実行してください。")


def wrap(text, n):
    lines = []
    for part in text.split("\n"):
        while len(part) > n:
            cut = n
            half = -(-len(part) // 2)
            if half <= n:
                cut = half
                marks = [i + 1 for i, ch in enumerate(part) if ch in "、。！？ " and i + 1 <= n and len(part) - i - 1 <= n]
                if marks:
                    cut = min(marks, key=lambda i: abs(i - half))
            while cut < len(part) and part[cut] in NO_START:
                cut += 1
            lines.append(part[:cut].strip())
            part = part[cut:]
        if part.strip():
            lines.append(part.strip())
    return lines


def text_image(lines, size, fill, edge, width, weight="Black", gap=1.16):
    f = font(size, weight)
    fills = fill if isinstance(fill, list) else [fill] * len(lines)
    boxes = [f.getlength(s) for s in lines]
    w, h = int(max(boxes)) + width * 2 + 8, int(size * gap * len(lines)) + width * 2 + size // 4
    im = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(im)
    for i, s in enumerate(lines):
        d.text((w / 2, width + size * gap * (i + 0.5)), s, font=f, fill=fills[i], anchor="mm", stroke_width=width, stroke_fill=edge)
    return im


FX = ("lines", "dark", "flash", "punch", "shake", "red", "split", "gray", "rewind", "cold", "holy")


class Captions:
    def __init__(self, plan):
        self.plan, self.cache = plan, {}
        self.combos = []
        for a, b, n in plan.get("combos", []):
            if self.combos and self.combos[-1][2] == n and a - self.combos[-1][1] < 0.01:
                self.combos[-1][1] = b  # 同じ数字が続くときは出し直さない
            else:
                self.combos.append([a, b, n])
        self.top, self.height = LAYOUTS[plan["layout"]]
        lines = plan["title"]
        size = min(92, int(940 / max(len(s) for s in lines)))
        colors = (["#ffffff"] + [plan["accent"]] * len(lines))[:len(lines)]
        self.title = text_image(lines, size, colors, "#16161c", 11 if self.top == 0 else 0, gap=1.30)

    def _sub(self, text, hot=False):
        key = ("sub", text, hot)
        if key not in self.cache:
            lines = wrap(text, 11)
            size = 84 if max(map(len, lines)) <= 9 else 76
            if hot:         # 目立たせるセリフ。赤で大きく、白いふち
                size += 18
                im = text_image(lines, size, "#ff2f22", "#ffffff", 13)
                edge = text_image(lines, size, "#16161c", "#16161c", 21)
                edge.paste(im, ((edge.width - im.width) // 2, (edge.height - im.height) // 2), im)
                self.cache[key] = edge
            else:
                self.cache[key] = text_image(lines, size, "#ffffff", "#16161c", 13)
        return self.cache[key]

    def _tag(self, text):
        key = "tag:" + text
        if key not in self.cache:
            f = font(min(130, int(760 / max(3, len(text) * 0.8))))
            w, h = int(f.getlength(text)) + 90, int(f.size * 1.35)
            im = Image.new("RGBA", (w + 20, h + 20))
            d = ImageDraw.Draw(im)
            d.rounded_rectangle((10, 14, w + 10, h + 14), 34, fill="#16161c")
            d.rounded_rectangle((6, 4, w + 6, h + 4), 34, fill=self.plan["accent"])
            d.text((w / 2 + 6, h / 2 + 2), text, font=f, fill="#16161c", anchor="mm")
            self.cache[key] = im.rotate(3, expand=True, resample=Image.BICUBIC)
        return self.cache[key]

    def _lines(self, n, color):
        """集中線。"""
        key = ("lines", n, color)
        if key not in self.cache:
            rnd, w, h = random.Random(n), W, self.height
            im = Image.new("RGBA", (w, h), color + (0,))
            d = ImageDraw.Draw(im)
            for _ in range(74):
                a, wide = rnd.uniform(0, math.tau), rnd.uniform(0.006, 0.026)
                far, near = 1100, rnd.uniform(430, 640)
                pts = [(w / 2 + far * math.cos(a - wide), h / 2 + far * math.sin(a - wide)),
                       (w / 2 + far * math.cos(a + wide), h / 2 + far * math.sin(a + wide)),
                       (w / 2 + near * math.cos(a), h / 2 + near * math.sin(a) * 1.05)]
                d.polygon(pts, fill=color + (rnd.randint(150, 235),))
            self.cache[key] = im
        return self.cache[key]

    def _rays(self):
        if "rays" not in self.cache:
            w, h = W, self.height
            im = Image.new("RGB", (w // 4, h // 4), "#000000")
            d = ImageDraw.Draw(im)
            for i in range(11):
                a = math.radians(90 + (i - 5) * 13)
                d.polygon([(w / 8, -40)] + [(w / 8 + 520 * math.cos(a + q), -40 + 520 * math.sin(a + q)) for q in (-0.055, 0.055)], fill="#8a7434")
            soft = im.filter(ImageFilter.GaussianBlur(6)).resize((w, h), Image.BICUBIC)
            self.cache["rays"] = ImageChops.add(soft, Image.new("RGB", (w, h), "#1a1408"))
        return self.cache["rays"]

    def _combo(self, page, t):
        """ゲームのようなコンボの数字。"""
        for a, b, n in self.combos:
            if a <= t < b:
                key = f"combo:{n}"
                if key not in self.cache:
                    f1, f2, word = font(210), font(80), self.plan.get("combo_word", "回避！")
                    im = Image.new("RGBA", (1000, 310))
                    d = ImageDraw.Draw(im)
                    x = 30 + f1.getlength(str(n))
                    hot = ["#7de3ff", "#7dffa0", "#ffe23d", "#ff9a2e", "#ff4b3e", "#ff4bd8"][min(5, n - 1)]
                    d.text((26, 232), str(n), font=f1, fill=hot, anchor="ls", stroke_width=12, stroke_fill="#16161c")
                    d.text((x + 16, 230), word, font=f2, fill="#ffffff", anchor="ls", stroke_width=9, stroke_fill="#16161c")
                    self.cache[key] = im.crop((0, 0, int(x + 34 + f2.getlength(word)), 310)).rotate(-5, expand=True, resample=Image.BICUBIC)
                im, age = self.cache[key], t - a
                k = 1 + 0.6 * math.exp(-age * 15)
                im = im.resize((int(im.width * k), int(im.height * k)), Image.BICUBIC)
                page.paste(im, (24, self.top + 6), im)

    def _effects(self, im, t):
        for a, b, names in self.plan.get("fx", []):
            if not a <= t < b:
                continue
            age, w, h = t - a, im.width, im.height
            zoom, dx, dy = 1.0, 0.0, 0.0
            if "punch" in names:
                zoom += 0.24 * math.exp(-age * 11)
            if "shake" in names:
                q = 26 * (0.45 + 0.55 * math.exp(-age * 4))
                zoom += 0.05
                dx, dy = q * math.sin(t * 91), q * math.sin(t * 113 + 1)
            if zoom != 1.0:
                cw, ch = w / zoom, h / zoom
                x = min(max((w - cw) / 2 + dx, 0), w - cw)
                y = min(max((h - ch) / 2 + dy, 0), h - ch)
                im = im.resize((w, h), Image.BICUBIC, (x, y, x + cw, y + ch))
            if "split" in names:
                r, g, bl = im.split()
                s = int(5 + 16 * math.exp(-age * 5))
                im = Image.merge("RGB", (ImageChops.offset(r, s, 0), g, ImageChops.offset(bl, -s, 0)))
            if "gray" in names:
                im = ImageEnhance.Color(im).enhance(0.12)
            if "cold" in names:
                im = Image.blend(im, ImageChops.multiply(ImageEnhance.Brightness(ImageEnhance.Color(im).enhance(0.45)).enhance(1.5), Image.new("RGB", im.size, "#b4ccff")), 0.75)
            if "holy" in names:         # 天からの光
                im = Image.blend(im, ImageChops.screen(im, self._rays()), min(1, age / 0.35) * (0.85 + 0.15 * math.sin(t * 5)))
            if "rewind" in names:       # 巻き戻し
                im = ImageEnhance.Color(im).enhance(0.35)
                rnd = random.Random(int(t * 24))
                for _ in range(9):
                    y, bar = rnd.randrange(h - 60), rnd.randrange(8, 60)
                    im.paste(ImageChops.offset(im.crop((0, y, w, y + bar)), rnd.randrange(-120, 120), 0), (0, y))
                    ImageDraw.Draw(im).rectangle((0, y, w, y + 3), fill="#ffffff")
            if "red" in names:
                im = Image.blend(im, ImageChops.multiply(im, Image.new("RGB", im.size, "#ff5a3c")), 0.42)
            n = int(t * 14) % 6
            if "lines" in names:
                im.paste(self._lines(n, (255, 255, 255)), (0, 0), self._lines(n, (255, 255, 255)))
            if "dark" in names:
                im.paste(self._lines(n, (18, 18, 26)), (0, 0), self._lines(n, (18, 18, 26)))
            if "flash" in names and age < 0.22:
                im = Image.blend(im, Image.new("RGB", im.size, "#ffffff"), 0.92 * (1 - age / 0.22))
        return im

    def _count(self, page, t):
        """数字が動くカウンター。"""
        for a, b, c in self.plan.get("counts", []):
            if not a <= t < b:
                continue
            k = min(1.0, (t - a) / max(0.01, (b - a) * 0.86))
            n = c.get("digits", 0)
            show = lambda v: f"{v:,.{n}f}"
            v = c["from"] + (c["to"] - c["from"]) * k
            f1, f2 = font(46), font(92)
            num, w1, w3 = show(v), f1.getlength(c.get("label", "")), f1.getlength(c.get("unit", ""))
            wide = max(f2.getlength(show(max(abs(c['from']), abs(c['to'])))), f2.getlength(num))
            w = int(w1 + wide + w3 + 100)
            im = Image.new("RGBA", (w, 128))
            d = ImageDraw.Draw(im)
            d.rounded_rectangle((0, 0, w - 1, 127), 30, fill="#16161ce8", outline=c.get("color", "#ff4b3e"), width=6)
            d.text((30, 84), c.get("label", ""), font=f1, fill="#ffffff", anchor="ls")
            d.text((40 + w1 + wide, 98), num, font=f2, fill=c.get("color", "#ff4b3e"), anchor="rs")
            d.text((54 + w1 + wide, 84), c.get("unit", ""), font=f1, fill="#ffffff", anchor="ls")
            page.paste(im, (int(MIDDLE - w / 2), self.top + 28), im)

    def _words(self, page, t):
        """画面いっぱいの擬音や倍率。"""
        for a, b, text in self.plan.get("words", []):
            if a <= t < b:
                key = "word:" + text
                if key not in self.cache:
                    size = min(230, int(900 / max(2.2, len(text))))
                    im = text_image([text], size, "#ffe23d", "#16161c", max(10, size // 11))
                    edge = text_image([text], size, "#ffffff", "#ffffff", max(16, size // 7))
                    edge.paste(im, ((edge.width - im.width) // 2, (edge.height - im.height) // 2), im)
                    self.cache[key] = edge.rotate(6, expand=True, resample=Image.BICUBIC)
                im, age = self.cache[key], t - a
                k = (1.0 + 0.9 * math.exp(-age * 16)) * (1 + 0.02 * math.sin(t * 60))
                im = im.resize((int(im.width * k), int(im.height * k)), Image.BICUBIC)
                page.paste(im, (int(W / 2 - im.width / 2), int((1395 if self.top else 1330) - im.height / 2)), im)

    @staticmethod
    def _paste(page, im, cx, cy, age):
        k = 1.0 if age >= 0.16 else 0.72 + 0.28 * (age / 0.16) + 0.16 * (1 - abs(age / 0.08 - 1))
        if k != 1.0:
            im = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.BICUBIC)
        page.paste(im, (int(cx - im.width / 2), int(cy - im.height / 2)), im)

    def draw(self, frame, t):
        t += 1e-4  # つなぎ目のコマで前後の字幕が重ならないように
        page = Image.new("RGB", (W, H), "#000000")
        if frame.size != (W, self.height):
            frame = frame.resize((W, self.height), Image.LANCZOS)
        page.paste(self._effects(frame.convert("RGB"), t), (0, self.top))
        page.paste(self.title, ((W - self.title.width) // 2, (268 if self.top else 250) - self.title.height // 2), self.title)
        self._words(page, t)
        self._count(page, t)
        self._combo(page, t)
        for a, b, text, hot in self.plan["subs"]:
            if a <= t < b:
                self._paste(page, self._sub(text, hot), MIDDLE, 1450 if self.top else 1360, t - a)
        for a, b, text in self.plan["tags"]:
            if a <= t < b:
                self._paste(page, self._tag(text), MIDDLE if self.top else W / 2, 520, t - a)
        return page
