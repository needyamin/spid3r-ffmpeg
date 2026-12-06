// examples/02_mux_mp4_mkv.mt — Merge H.264 video + AAC audio into MP4 or multi-track MKV.

import "src/media" as media;

fn main() {
    // 1. One-call lossless mux: H.264 video + AAC audio -> MP4
    let r1 = media.mux("video.h264", "audio.aac", "output.mp4");
    if r1.is_ok() {
        let mr = r1.unwrap();
        println("MP4 mux status: " + mr.status + " -> " + mr.output);
    } else {
        println("MP4 mux error: " + string(r1.unwrap_err()));
    }

    // 2. Multi-track MKV mux with language metadata and subtitles
    let r2 = media.muxer()
        .add_video("video.h264")
        .add_audio("english.aac", map("language", "eng", "title", "English"))
        .add_audio("spanish.aac", map("language", "spa", "title", "Spanish"))
        .add_subtitle("captions.srt", map("language", "eng"))
        .container("mkv")
        .shortest(true)
        .tag("title", "Spid3r Demo")
        .on_progress(fn(p) {
            println("[mux] " + p.format());
        })
        .save("movie.mkv");

    if r2.is_ok() {
        let mr2 = r2.unwrap();
        println("MKV mux status: " + mr2.status + " -> " + mr2.output);
    } else {
        println("MKV mux error: " + string(r2.unwrap_err()));
    }
}
