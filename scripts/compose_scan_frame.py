#!/usr/bin/env python3
"""把一张码合成进扫码页的取景框里，得到商店图用的原图。

为什么需要这一步：
    模拟器没有摄像头，`LEITORQR_FAKE_CAMERA=1` 只能画一块虚化背景，
    取景框里是空的 —— 空取景框当商店图没有说服力。
    这里把用 App 自己的渲染器生成的码贴进框内（轻微倾斜 + 投影），
    得到「相机正对着一张码」的画面。

边界（不要模糊）：
    - 界面本身是 `shot.sh` 从 App 里真实截的，1:1 未改动；
    - 只有取景框内的「摄像头画面」是合成的，不是真机拍摄；
    - 码是用 App 自己的渲染器生成的真码，贴完仍可用 Vision 解出，
      所以用户拿手机对着商店图是能扫开的。

两种模式：
    默认      二维码：方形白卡 + 倾斜 -5°
    --barcode 一维条码：横长价签（码 + 人眼可读数字）+ 倾斜 -2°。
              数字是 EAN-13 标准的 3 组写法，只为让它看起来像一张真实价签；
              条码本身没有被改动，贴完照样能解（脚本末尾会提示去复验）。

用法：
    swift scripts/gen_single_qr.swift "https://cafe-central.pt" /tmp/scan_qr.png 17
    python3 scripts/compose_scan_frame.py .build/shots/s_scan.png .build/shots/s_scan_frame.png
    python3 scripts/compose_scan_frame.py --barcode .build/shots/s_scan.png .build/shots/s_scan_bars.png
"""
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# 取景框四边（1206 宽的截图实测；换机型/改 lensSide 后要重新量）
HOLE = (207, 845, 998, 1636)
PAPER = (247, 247, 245)
SUPERSAMPLE = 4          # 旋转前放大，消掉锯齿
TILT = -5.0
TILT_BARCODE = -2.0
QR_PATH = "/tmp/scan_qr.png"
BARCODE_PATH = ".build/barcodes/ean13.png"   # LEITORQR_DUMP_BARCODES=1 导出
DIGITS_FONT = "/System/Library/Fonts/Helvetica.ttc"


def compose(shot_path: str, out_path: str) -> None:
    base = Image.open(shot_path).convert("RGB")
    qr = Image.open(QR_PATH).convert("RGB")

    pad = 22
    side = qr.width + pad * 2
    paper = Image.new("RGB", (side, side), PAPER)
    paper.paste(qr, (pad, pad))

    big = paper.resize((side * SUPERSAMPLE, side * SUPERSAMPLE), Image.LANCZOS)
    mask_big = Image.new("L", (side * SUPERSAMPLE, side * SUPERSAMPLE), 0)
    ImageDraw.Draw(mask_big).rounded_rectangle(
        [0, 0, side * SUPERSAMPLE - 1, side * SUPERSAMPLE - 1],
        radius=12 * SUPERSAMPLE, fill=255,
    )

    rot = big.rotate(TILT, resample=Image.BICUBIC, expand=True, fillcolor=PAPER)
    rot_mask = mask_big.rotate(TILT, resample=Image.BICUBIC, expand=True, fillcolor=0)
    rot = rot.resize((rot.width // SUPERSAMPLE, rot.height // SUPERSAMPLE), Image.LANCZOS)
    rot_mask = rot_mask.resize(
        (rot_mask.width // SUPERSAMPLE, rot_mask.height // SUPERSAMPLE), Image.LANCZOS
    )

    cx = (HOLE[0] + HOLE[2]) // 2
    cy = (HOLE[1] + HOLE[3]) // 2
    x, y = cx - rot.width // 2, cy - rot.height // 2

    shadow = rot_mask.filter(ImageFilter.GaussianBlur(16)).point(lambda v: int(v * 0.42))
    base.paste((10, 14, 20), (x - 4, y + 14), shadow)
    base.paste(rot, (x, y), rot_mask)
    base.save(out_path)
    print(f"OK  {out_path}  ({base.width}x{base.height}, 码 {rot.width}px)")


def barcode_label(target_width: int) -> Image.Image:
    """把导出的 EAN-13 位图拼成一张价签：白底 + 条码 + 下方人眼可读数字。"""
    raw = Image.open(BARCODE_PATH).convert("RGBA")
    white = Image.new("RGBA", raw.size, (255, 255, 255, 255))
    bars = Image.alpha_composite(white, raw).convert("RGB")
    bars = bars.resize(
        (target_width, round(target_width * bars.height / bars.width)), Image.LANCZOS
    )

    pad_x, pad_y = 30, 32
    digits_h = round(target_width * 0.055)
    label_w = bars.width + pad_x * 2
    label_h = pad_y * 2 + bars.height + digits_h
    label = Image.new("RGB", (label_w, label_h), PAPER)

    # 先按超采样画，最后整体缩小，避免数字边缘发毛。
    big = label.resize((label_w * SUPERSAMPLE, label_h * SUPERSAMPLE), Image.LANCZOS)
    draw = ImageDraw.Draw(big)
    big.paste(
        bars.resize((bars.width * SUPERSAMPLE, bars.height * SUPERSAMPLE), Image.LANCZOS),
        (pad_x * SUPERSAMPLE, pad_y * SUPERSAMPLE),
    )

    font = ImageFont.truetype(DIGITS_FONT, digits_h * SUPERSAMPLE)
    text = "5  901234  123457"
    box = draw.textbbox((0, 0), text, font=font)
    draw.text(
        (
            (label_w * SUPERSAMPLE - (box[2] - box[0])) // 2,
            (pad_y * SUPERSAMPLE + bars.height * SUPERSAMPLE) - box[1] + 6 * SUPERSAMPLE,
        ),
        text,
        font=font,
        fill=(24, 26, 30),
    )
    return big.resize((label_w, label_h), Image.LANCZOS)


def compose_barcode(shot_path: str, out_path: str) -> None:
    base = Image.open(shot_path).convert("RGB")
    hole_w = HOLE[2] - HOLE[0]
    # 留一点余量，价签不顶满框边——真实拍摄里也不总是刚好卡满。
    label = barcode_label(round(hole_w * 0.88))

    big = label.resize(
        (label.width * SUPERSAMPLE, label.height * SUPERSAMPLE), Image.LANCZOS
    )
    mask_big = Image.new("L", big.size, 0)
    ImageDraw.Draw(mask_big).rounded_rectangle(
        [0, 0, big.width - 1, big.height - 1], radius=10 * SUPERSAMPLE, fill=255
    )

    rot = big.rotate(TILT_BARCODE, resample=Image.BICUBIC, expand=True, fillcolor=PAPER)
    rot_mask = mask_big.rotate(TILT_BARCODE, resample=Image.BICUBIC, expand=True, fillcolor=0)
    rot = rot.resize((rot.width // SUPERSAMPLE, rot.height // SUPERSAMPLE), Image.LANCZOS)
    rot_mask = rot_mask.resize(
        (rot_mask.width // SUPERSAMPLE, rot_mask.height // SUPERSAMPLE), Image.LANCZOS
    )

    cx = (HOLE[0] + HOLE[2]) // 2
    cy = (HOLE[1] + HOLE[3]) // 2
    x, y = cx - rot.width // 2, cy - rot.height // 2

    shadow = rot_mask.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.4))
    base.paste((10, 14, 20), (x - 3, y + 12), shadow)
    base.paste(rot, (x, y), rot_mask)
    base.save(out_path)
    print(f"OK  {out_path}  ({base.width}x{base.height}, 价签 {rot.width}x{rot.height}px)")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    barcode = "--barcode" in sys.argv
    if len(args) != 2:
        sys.exit("用法: compose_scan_frame.py [--barcode] <输入截图> <输出路径>")
    (compose_barcode if barcode else compose)(args[0], args[1])
