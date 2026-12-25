"""Run from the repository root with Playwright, Chrome and imageio-ffmpeg."""
import base64
from pathlib import Path
import subprocess
import tempfile

from imageio_ffmpeg import get_ffmpeg_exe
from playwright.sync_api import sync_playwright


def render():
    assets = Path("Wallpaper")
    html = (assets / "index.html").read_text()
    for name in ("cat.png", "lids.png", "foreleg.png"):
        data = base64.b64encode((assets / name).read_bytes()).decode()
        html = html.replace(name, "data:image/png;base64," + data)
    with sync_playwright() as playwright, tempfile.TemporaryDirectory(dir=".") as temp:
        browser = playwright.chromium.launch(channel="chrome")
        page = browser.new_page(viewport={"width": 1600, "height": 1000})
        page.set_content(html)
        page.evaluate("Promise.all([cat.decode(),lids.decode(),foreleg.decode()])")
        if not page.evaluate("""() => {
            render(0,true);
            const start=canvas.toDataURL();
            render(10,true);
            return canvas.toDataURL()===start;
        }"""):
            raise ValueError("Lock animation seam mismatch")
        movie = Path(temp) / "Lock.mp4"
        command = [
            get_ffmpeg_exe(), "-loglevel", "error", "-f", "image2pipe",
            "-framerate", "30", "-c:v", "mjpeg", "-i", "-", "-c:v", "libx264",
            "-threads", "4", "-pix_fmt", "yuv420p", "-crf", "16",
            "-movflags", "+faststart", str(movie),
        ]
        with subprocess.Popen(command, stdin=subprocess.PIPE) as proc:
            for frame in range(300):
                jpeg = page.evaluate(
                    "t=>{render(t,true);return canvas.toDataURL('image/jpeg',.96).split(',')[1]}",
                    frame / 30,
                )
                proc.stdin.write(base64.b64decode(jpeg))
        if proc.returncode:
            raise subprocess.CalledProcessError(proc.returncode, command)
        movie.replace(assets / movie.name)
        browser.close()


if __name__ == "__main__":
    render()
