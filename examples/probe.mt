// probe.mt — deep media introspection with ffprobe JSON.
import "ffmpeg/lib" as ff;

fn main() {
    let path = "movie.mkv";

    let streams = ff.streams(path);
    if streams.is_err() {
        println("error: " + string(streams.unwrap_err()));
        return 1;
    }
    let all = streams.unwrap();
    println("stream count: " + string(len(all)));
    let i = 0;
    while i < len(all) {
        let s = all[i];
        println("  #" + string(s["index"]) + " " + string(s["codec_type"])
            + " " + string(s["codec_name"]));
        i += 1;
    }

    let d = ff.duration(path);
    if d.is_ok() {
        println("duration: " + ff.tstr(float(d.unwrap())));
    }
    let f = ff.fps(path);
    if f.is_ok() {
        println("fps: " + ff.fstr(float(f.unwrap()), 3));
    }
    let frames = ff.frames_est(path);
    if frames.is_ok() {
        println("frames (est): " + string(frames.unwrap()));
    }
    let chapters = ff.chapters(path);
    if chapters.is_ok() {
        println("chapters: " + string(len(chapters.unwrap())));
    }
    return 0;
}
