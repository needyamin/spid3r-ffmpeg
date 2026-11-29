// batch.mt — parallel directory conversion with per-file results.
import "ffmpeg/lib" as ff;

fn main() {
    let summary = ff.batch_convert("./clips_in", "./clips_out",
        list("avi", "mov", "wmv"), "mp4",
        map(
            "workers", 4,
            "preset", "h264_web",
            "strip_metadata", true
        ));
    if summary.is_err() {
        println("batch failed: " + string(summary.unwrap_err()));
        return 1;
    }
    let s = summary.unwrap();
    println(ff.batch_summary_line(s));
    let results = s["results"];
    let i = 0;
    while i < len(results) {
        let r = results[i];
        if bool(r["ok"]) {
            println("  ok: " + string(r["input"]) + " -> " + string(r["output"]));
        } else {
            println("  FAILED: " + string(r["input"]) + " (" + string(r["error"]) + ")");
        }
        i += 1;
    }
    return 0;
}
