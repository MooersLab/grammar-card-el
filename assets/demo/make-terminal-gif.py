# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "pyte"]
# ///
"""Record grammar-card in a terminal and save ../images/demo-terminal.gif.

Run from any directory:  uv run assets/demo/make-terminal-gif.py

The script starts "emacs -nw" in a pseudo-terminal, sends key presses,
and draws the resulting screens.  It needs no display server.  Set
DEMO_FONT to the path of a monospaced font if none is found.
"""

import fcntl
import os
import pty
import select
import signal
import struct
import termios
import time
from pathlib import Path

import pyte
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parent / "images" / "demo-terminal.gif"
COLUMNS, ROWS = 76, 24
FONT_SIZE = 18
QUIET_SECONDS = 1.0  # longer than the 0.5 s idle delay before a card opens
FOREGROUND, BACKGROUND = "#000000", "#ffffff"
CAPTION_COLOR, CAPTION_BACKGROUND = "#2f4fd1", "#e8e8e8"
FONTS = [
    os.environ.get("DEMO_FONT", ""),
    "/System/Library/Fonts/Menlo.ttc",
    "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
]

# Each step is (keys to send, caption, milliseconds on screen).
STEPS = [
    (b"", "grammar-card in a terminal", 1600),
    (b"\x13prov\r", "C-s prov RET   rest the cursor on an underline", 3000),
    (b"\x03ga", "C-c g a   act on this card", 2400),
    (b"2", "2   pick alternative 2; the next card opens", 3000),
    (b"\r", "RET   accept the suggestion", 2600),
    (b"d", "d   dismiss the issue", 2600),
    (b"\x0e\x0e", "C-n C-n   move away and the card closes", 2600),
]


def start_emacs() -> tuple[int, int]:
    """Start Emacs in a pseudo-terminal and return its pid and descriptor."""
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(HERE)
        os.environ.update(TERM="xterm-256color", COLORTERM="truecolor")
        emacs = os.environ.get("EMACS", "emacs")
        # The size must be set before Emacs reads it.
        size = struct.pack("HHHH", ROWS, COLUMNS, 0, 0)
        fcntl.ioctl(0, termios.TIOCSWINSZ, size)
        os.execvp(emacs, [emacs, "-nw", "-Q", "-l", "terminal.el"])
    return pid, fd


def read_until_quiet(fd: int, stream: pyte.ByteStream) -> None:
    """Feed Emacs output to STREAM until no more arrives for a while."""
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        ready, _, _ = select.select([fd], [], [], QUIET_SECONDS)
        if not ready:
            return
        stream.feed(os.read(fd, 65536))


def color(name: str, default: str) -> str:
    """Return a Pillow color for the pyte color NAME."""
    if name == "default":
        return default
    if len(name) == 6 and all(c in "0123456789abcdefABCDEF" for c in name):
        return f"#{name}"
    return name


def draw_screen(
    screen: pyte.Screen, caption: str, font: ImageFont.FreeTypeFont
) -> Image.Image:
    """Return a picture of SCREEN with CAPTION above it."""
    width = round(font.getlength("M"))
    height = sum(font.getmetrics()) + 2
    image = Image.new("RGB", (COLUMNS * width, (ROWS + 1) * height), BACKGROUND)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, image.width, height), fill=CAPTION_BACKGROUND)
    draw.text((width, 0), caption, font=font, fill=CAPTION_COLOR)
    for row in range(ROWS):
        for column in range(COLUMNS):
            cell = screen.buffer[row][column]
            front = color(cell.fg, FOREGROUND)
            back = color(cell.bg, BACKGROUND)
            at_cursor = (row, column) == (screen.cursor.y, screen.cursor.x)
            if cell.reverse != at_cursor:
                front, back = back, front
            x, y = column * width, (row + 1) * height
            draw.rectangle((x, y, x + width - 1, y + height - 1), fill=back)
            draw.text((x, y), cell.data, font=font, fill=front)
            if cell.bold:  # drawing twice, one pixel apart, looks bold
                draw.text((x + 1, y), cell.data, font=font, fill=front)
            if cell.underscore:
                draw.line((x, y + height - 3, x + width, y + height - 3), fill=front)
            if cell.strikethrough:
                middle = y + height // 2
                draw.line((x, middle, x + width, middle), fill=front)
    return image


def main() -> None:
    """Play the steps and save the GIF."""
    font_path = next(path for path in FONTS if path and Path(path).exists())
    font = ImageFont.truetype(font_path, FONT_SIZE)
    screen = pyte.Screen(COLUMNS, ROWS)
    stream = pyte.ByteStream(screen)
    pid, fd = start_emacs()
    frames = []
    try:
        read_until_quiet(fd, stream)
        for keys, caption, _ in STEPS:
            if keys:
                os.write(fd, keys)
                read_until_quiet(fd, stream)
            frames.append(draw_screen(screen, caption, font))
    finally:
        # Kill Emacs rather than quit, so notes.org is never saved.
        os.kill(pid, signal.SIGKILL)
        os.waitpid(pid, 0)
    frames = [frame.quantize(colors=64) for frame in frames]
    frames[0].save(
        OUTPUT,
        save_all=True,
        append_images=frames[1:],
        duration=[milliseconds for _, _, milliseconds in STEPS],
        loop=0,
        optimize=True,
    )


if __name__ == "__main__":
    main()
