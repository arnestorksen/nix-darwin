"""scan-negatives: scan a 35mm colour negative strip on the Canon PIXMA MG8250
transparency unit, split it into frames, convert to positives and save them as
16-bit TIFFs in the next free cartridge folder of the negative library.

Loading: strip turned over exactly as for the calibration scan (frames read
correctly after the fixed 90 degree rotation done here). Use --flip if a strip
comes out mirrored.
"""
import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import tifffile
from PIL import Image
from scipy.ndimage import gaussian_filter, gaussian_filter1d

DEFAULT_LIBRARY = Path("/mnt/data/arne/Pictures - not synced/Negativ scanning")

# Film window of the transparency unit (mm, in scanner coordinates).
FILM_LEFT_MM = 85
FILM_WIDTH_MM = 28
FILM_TOP_MM = 30
PITCH_MM = 37.9          # distance between frames on the strip
LEADER_MM = 9            # extra length scanned beyond the frames
CLEAR_LEVEL = 0.3        # green level above which we see bare light (no film)
LIT_LEVEL = 0.02         # below this the transparency lamp is not lit
FRAME_WIDTH_MM = 36.2    # width saved per frame (35mm frame, same as old Windows scans)

# Tone curves: film density (-log10 of transmittance relative to the unexposed
# film base) -> output level 0..1, per colour channel. Fitted against the old
# Canon Windows scans of the same frames, so results look like those.
TONE = {
    0: [(0.0, 0.043), (0.05, 0.062), (0.1, 0.093), (0.15, 0.134), (0.2, 0.187),
        (0.25, 0.251), (0.3, 0.329), (0.35, 0.417), (0.4, 0.501), (0.45, 0.611),
        (0.5, 0.714), (0.55, 0.797), (0.6, 0.861), (0.65, 0.902), (0.7, 0.930),
        (0.8, 0.970), (0.9, 1.0)],
    1: [(0.0, 0.025), (0.05, 0.039), (0.1, 0.058), (0.15, 0.084), (0.2, 0.118),
        (0.25, 0.159), (0.3, 0.211), (0.35, 0.272), (0.4, 0.336), (0.45, 0.405),
        (0.5, 0.478), (0.55, 0.554), (0.6, 0.641), (0.65, 0.724), (0.7, 0.781),
        (0.75, 0.825), (0.8, 0.862), (0.9, 0.915), (1.1, 1.0)],
    2: [(0.0, 0.027), (0.05, 0.036), (0.1, 0.053), (0.15, 0.078), (0.2, 0.118),
        (0.25, 0.167), (0.3, 0.233), (0.35, 0.322), (0.4, 0.413), (0.45, 0.536),
        (0.5, 0.635), (0.55, 0.725), (0.6, 0.794), (0.65, 0.839), (0.7, 0.896),
        (0.85, 1.0)],
}


def die(msg):
    print(f"scan-negatives: {msg}", file=sys.stderr)
    sys.exit(1)


def find_device():
    out = subprocess.run(["scanimage", "-L"], capture_output=True, text=True).stdout
    m = re.search(r"device `(pixma:[^']+)'", out)
    if not m:
        die("no Canon (pixma) scanner found. Is it on and on the network? (scanimage -L)")
    return m.group(1)


def scan_strip(device, dpi, frames, dest):
    length = frames * PITCH_MM + LEADER_MM
    cmd = [
        "scanimage", "-d", device, "--source", "Transparency Unit",
        "--resolution", str(dpi), "--mode", "Color", "--format=tiff",
        "-l", str(FILM_LEFT_MM), "-t", str(FILM_TOP_MM),
        "-x", str(FILM_WIDTH_MM), "-y", f"{length:.1f}",
    ]
    print(f"Scanning {frames} frame slots at {dpi} dpi on {device} ...", flush=True)
    with open(dest, "wb") as f:
        rc = subprocess.run(cmd, stdout=f).returncode
    if rc != 0:
        die(f"scanimage failed (exit {rc})")


def split_and_convert(raw, dpi, flip):
    mm = dpi / 25.4
    a = np.rot90(raw, k=-1)                    # scanner axis -> film runs left to right
    if flip:
        a = a[:, ::-1]
    h, w, _ = a.shape
    step = 4
    gs = a[::step, ::step, 1].astype(np.float32) / 65535

    # Rough window rows: only used to get a brightness profile along the strip.
    rp = np.percentile(gs, 70, axis=1)
    rows = np.where(rp > LIT_LEVEL)[0]
    if len(rows) == 0:
        die("no film window found in the scan (is a strip loaded?)")
    trim = int(150 / 2400 * dpi) // step
    cp = gs[rows.min() + trim:rows.max() + 1 - trim].mean(axis=0)
    sm = gaussian_filter1d(cp, 40 / step)

    # The film is the longest stretch that is neither bare lamp light (bright)
    # nor unlit. It can sit anywhere along the scan, with or without a leader.
    is_film = (sm > LIT_LEVEL) & (sm <= CLEAR_LEVEL)
    runs, start = [], None
    for i, v in enumerate(np.append(is_film, False)):
        if v and start is None:
            start = i
        elif not v and start is not None:
            runs.append((start, i))
            start = None
    if not runs:
        die("no film found in the scan (is a strip loaded?)")
    s0, e0 = max(runs, key=lambda r: r[1] - r[0])
    if (e0 - s0) * step < 15 * mm:
        die("no film strip found in the scan (is a strip loaded?)")
    xs, xe = s0 * step, e0 * step

    # Exact window rows, measured on the film itself.
    mid = (e0 - s0) // 10
    rp2 = np.median(gs[:, s0 + mid:e0 - mid], axis=1)
    rows = np.where(rp2 > LIT_LEVEL)[0]
    y0, y1 = rows.min() * step, (rows.max() + 1) * step

    pitch = PITCH_MM * mm
    n = max(1, int(round((xe - xs) / pitch)))
    pitch = (xe - xs) / n
    win = int(3.7 * mm)
    gaps = []
    for k in range(1, n):
        c0 = int(xs + k * pitch)
        lo, hi = max(0, c0 - win), min(w, c0 + win)
        gaps.append(lo + step * int(np.argmax(sm[lo // step:hi // step])))

    # Colour of the unexposed film base (orange mask) from the frame gaps.
    ya, yb = y0 + int(200 / 2400 * dpi), y1 - int(200 / 2400 * dpi)
    if gaps:
        hw = int(0.25 * mm)
        base = np.mean([[np.percentile(a[ya:yb:2, g - hw:g + hw, ch], 90)
                         for ch in range(3)] for g in gaps], axis=0) / 65535
    else:
        base = np.array([np.percentile(a[ya:yb:4, xs:xe:4, ch], 99.5)
                         for ch in range(3)]) / 65535
    print(f"Found {n} frame(s); film base colour {np.round(base, 3)}")

    # Every frame is cut at a fixed width, centred between its two gaps.
    if gaps:
        gp = float(np.mean(np.diff(gaps))) if len(gaps) > 1 else pitch
        ext = [gaps[0] - gp] + gaps + [gaps[-1] + gp]
        centres = [(ext[i] + ext[i + 1]) / 2 for i in range(n)]
    else:
        centres = [(xs + xe) / 2]
    half = int(FRAME_WIDTH_MM * mm / 2)
    vert_m = int(0.085 * mm)
    tone = [(np.array([p[0] for p in TONE[c]]), np.array([p[1] for p in TONE[c]]))
            for c in range(3)]
    frames = []
    for i, c in enumerate(centres):
        l, r = int(c) - half, int(c) + half
        if l < 0 or r > w:
            print(f"  slot {i + 1}: cut off by the scan edge, skipped")
            continue
        if l < xs - 0.5 * mm or r > xe + 0.5 * mm:
            print(f"  WARNING: frame {i + 1} reaches the edge of the lit film area; "
                  "its edge may be cut off (load the strip nearer the start of the guide)")
        f = a[y0 + vert_m:y1 - vert_m, l:r].astype(np.float32) / 65535
        if f[..., 1].mean() > CLEAR_LEVEL:
            print(f"  slot {i + 1}: empty, skipped")
            continue
        d = -np.log10(np.clip(f / base.astype(np.float32), 1e-4, 1.0))
        out = np.empty_like(d)
        for ch in range(3):
            out[..., ch] = np.interp(d[..., ch], tone[ch][0], tone[ch][1])
        frames.append(out)
    return frames


def sharpen_frame(img, amount, dpi):
    """Unsharp mask. Radius is 1.5 px at 2400 dpi and scales with resolution."""
    sigma = 1.5 * dpi / 2400
    blur = gaussian_filter(img, sigma=(sigma, sigma, 0))
    return np.clip(img + amount * (img - blur), 0, 1)


def resize_frame(img, factor):
    chans = []
    for ch in range(3):
        im = Image.fromarray(np.ascontiguousarray(img[..., ch]), mode="F")
        size = (round(im.width * factor), round(im.height * factor))
        chans.append(np.asarray(im.resize(size, Image.LANCZOS)))
    return np.clip(np.stack(chans, axis=-1), 0, 1)


def pick_roll(library, roll, name):
    folders = {}
    for p in library.iterdir():
        m = re.match(r"(\d+)", p.name)
        if p.is_dir() and m:
            folders[int(m.group(1))] = p
    if roll is None:
        roll = max(folders, default=0) + 1
    if roll in folders:
        return folders[roll], roll, False
    return library / (f"{roll} - {name}" if name else str(roll)), roll, True


def next_index(folder):
    nums = [int(m.group(1)) for p in folder.glob("IMG_*.tif")
            if (m := re.match(r"IMG_(\d+)", p.name))]
    return max(nums, default=0) + 1


def main():
    ap = argparse.ArgumentParser(
        description=__doc__.split("\n\n")[0],
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=f"""\
examples:
  scan-negatives --name 1992      first strip of a new cartridge: creates the
                                  next numbered folder, e.g. "90 - 1992"
  scan-negatives --roll 90        next strip of cartridge 90: adds frames to
                                  that folder, continuing the IMG_ numbering
  scan-negatives --hires          one strip at 4800 dpi, saved at 3200 dpi
  scan-negatives --sharpen        add mild sharpening (amount 0.4) to the frames
  scan-negatives --library ~/test --dry-run
                                  try it out without touching the real library

library:
  Cartridge folders live in:
    {DEFAULT_LIBRARY}
  Folders are matched by their leading number ("11 - 1992" is cartridge 11).
  Frames are saved as 16-bit TIFFs named IMG_0001.tif, IMG_0002.tif, ...

loading the strip:
  Load it the same way as the calibration strip. Use --flip if frames come
  out mirrored.
""",
    )
    ap.add_argument("--roll", type=int, help="cartridge number to add to (default: start the next new one)")
    ap.add_argument("--name", help='suffix for a NEW roll folder, e.g. "1992"')
    ap.add_argument("--frames", type=int, default=6, help="frame slots in the strip (default 6)")
    ap.add_argument("--hires", action="store_true", help="scan at 4800 dpi, save at 3200 dpi (slow, ~9 min/frame)")
    ap.add_argument("--sharpen", type=float, nargs="?", const=0.4, default=0, metavar="AMOUNT",
                    help="apply an unsharp mask to the saved frames (opt-in; default amount 0.4 "
                         "if given without a value). 0.4 makes the fine detail about as crisp as "
                         "the old Canon Windows scans; 1.0 and up looks crunchy. Leave it off for "
                         "an unsharpened master")
    ap.add_argument("--flip", action="store_true", help="mirror frames (if a strip was loaded the other way)")
    ap.add_argument("--device", help="SANE device (default: auto-detect Canon)")
    ap.add_argument("--library", type=Path, default=DEFAULT_LIBRARY, metavar="DIR",
                    help="folder that contains the cartridge folders; new frames are "
                         "saved in numbered subfolders of it. It must already exist. "
                         "Change it to scan somewhere else, e.g. a test folder "
                         "(default: %(default)s)")
    ap.add_argument("--keep-raw", type=Path, metavar="FILE", help="also save the raw strip scan here")
    ap.add_argument("--raw", type=Path, help="process an existing raw strip scan instead of scanning")
    ap.add_argument("--raw-dpi", type=int, default=2400, help="dpi of --raw (default 2400)")
    ap.add_argument("--dry-run", action="store_true", help="scan/convert but don't write into the library")
    args = ap.parse_args()

    if not args.library.is_dir():
        die(f"library not found: {args.library} (is the data disk mounted?)")

    if args.raw:
        dpi, raw_path, tmp = args.raw_dpi, args.raw, None
    else:
        dpi = 4800 if args.hires else 2400
        tmp = Path(tempfile.mkdtemp(prefix="scan-negatives-"))
        raw_path = tmp / "strip.tiff"
        scan_strip(args.device or find_device(), dpi, args.frames, raw_path)

    try:
        if args.keep_raw and not args.raw:
            shutil.copy(raw_path, args.keep_raw)
        raw = tifffile.imread(raw_path)
        frames = split_and_convert(raw, dpi, args.flip)
        del raw
    finally:
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)

    if not frames:
        die("no frames found")

    out_dpi = dpi
    if args.hires or dpi == 4800:
        frames = [resize_frame(f, 3200 / 4800) for f in frames]
        out_dpi = 3200
    if args.sharpen:
        frames = [sharpen_frame(f, args.sharpen, out_dpi) for f in frames]

    folder, roll, new = pick_roll(args.library, args.roll, args.name)
    idx = 1 if new else next_index(folder)
    print(f"Roll {roll}: {folder}{' (new)' if new else ''}, starting at IMG_{idx:04d}")
    if args.dry_run:
        print(f"Dry run: would write {len(frames)} frame(s).")
        return
    folder.mkdir(exist_ok=True)
    for f in frames:
        dest = folder / f"IMG_{idx:04d}.tif"
        tifffile.imwrite(dest, (f * 65535 + 0.5).astype(np.uint16), photometric="rgb",
                         compression="zlib", resolution=(out_dpi, out_dpi), resolutionunit="INCH")
        print(f"  wrote {dest.name}  {f.shape[1]}x{f.shape[0]}")
        idx += 1


if __name__ == "__main__":
    main()
