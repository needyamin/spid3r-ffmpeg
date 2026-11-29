// convert.mt — the everyday pipeline: inspect, convert, trim, gif, thumbnail.
import "ffmpeg/lib" as ff;

fn main() {
    let src = "input.avi";

    // what are we dealing with?
    let info = ff.media_info(src);
    if info.is_err() {
        println("cannot inspect " + src + ": " + string(info.unwrap_err()));
        return 1;
    }
    let i = info.unwrap();
    println("input: " + ff.fstr(float(i["duration"]), 1) + "s, "
        + string(i["width"]) + "x" + string(i["height"])
        + ", " + string(i["video_codec"]) + "/" + string(i["audio_codec"]));

    // web-optimized mp4 (h264 + aac + faststart), GPU if you have one:
    let conv = ff.convert(src, "out.mp4", map("preset", "h264_web"));
    if conv.is_err() or not bool(conv.unwrap()["ok"]) {
        println("convert failed");
        return 1;
    }
    let p = conv.unwrap()["progress"];
    println("converted: " + string(p["percent"]) + "% done at " + string(p["speed"]) + "x");

    // frame-exact 15s clip (re-encoded), or keyframe-snapped copy mode
    ff.trim("out.mp4", "clip.mp4", "00:00:30", "00:00:45", map("mode", "copy"));

    // shareable gif + poster frame
    ff.gif("clip.mp4", "clip.gif", map("fps", 12.0, "width", 480));
    ff.thumbnail("out.mp4", "poster.jpg", "00:01:00", map("width", 1280));

    println("done");
    return 0;
}
