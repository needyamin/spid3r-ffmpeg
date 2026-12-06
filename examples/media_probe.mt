// examples/media_probe.mt — Inspect media metadata cleanly without raw ffprobe JSON.
//
// Run: spid3r run examples/media_probe.mt -- path/to/video.mp4

import "src/media" as media;

fn main() {
    let cli = args();
    if len(cli) < 2 {
        println("Usage: spid3r run examples/media_probe.mt -- <media-file>");
        return;
    }
    let path = string(cli[1]);
    let res = media.probe(path);
    if res.is_err() {
        println("Probe failed: " + string(res.unwrap_err()));
        return;
    }
    let info = res.unwrap();
    println("Summary:    " + info.summary());
    println("Container:  " + info.container);
    println("Duration:   " + media.format_duration(info.duration));
    println("Bitrate:    " + string(info.bitrate) + " bps");
    if info.has_video {
        println("Video:      " + info.video_codec() + " " + string(info.width()) + "x" + string(info.height()) + " @" + string(info.fps()) + " fps");
    }
    if info.has_audio {
        println("Audio:      " + info.audio_codec() + " " + string(info.sample_rate()) + " Hz, " + string(info.channels()) + " ch");
    }
    println("Subtitles:  " + string(len(info.subtitle_streams)));
}
