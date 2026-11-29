// builder.mt — full control with the fluent FfmpegCmd builder.
// Options attach to the next input/output; raw() accepts any flag verbatim.
import "ffmpeg/lib" as ff;

fn main() {
    // watermark + text + audio fade, GPU-decoded, faststart mp4
    let c = ff.cmd()
        .input_hwaccel("auto")
        .input("raw.mov")
        .input("logo.png")
        .filter_complex("[1:v]scale=200:-2[wm];[0:v][wm]overlay=main_w-overlay_w-30:30[v]")
        .map("[v]")
        .map("0:a?")
        .video_codec("libx264")
        .crf(20)
        .preset("slow")
        .af("afade=t=out:st=115:d=5")
        .movflags("+faststart")
        .output("branded.mp4");

    println("will run: " + c.display());
    let res = c.run();
    if res.is_err() {
        println("engine error: " + string(res.unwrap_err()));
        return 1;
    }
    let cap = res.unwrap();
    if not bool(cap["ok"]) {
        println("ffmpeg error: " + string(cap["stderr"]).trim());
        return 1;
    }
    println("ok in " + string(cap["duration_ms"]) + " ms");

    // raw passthrough — literally anything ffmpeg supports
    let raw = ff.run_raw(list("-f", "lavfi", "-i", "testsrc=duration=2:size=320x240:rate=24",
        "-frames:v", "1", "-y", "frame.png"));
    if raw.is_ok() {
        println("raw command ok: " + string(raw.unwrap()["ok"]));
    }
    return 0;
}
