// examples/03_encode_audio_video.mt — High-level audio & video encoding without FFmpeg flags.

import "src/media" as media;

fn main() {
    // 1. Encode audio to MP3, AAC, WAV, and lossless FLAC
    let _ = media.encode_audio("master.wav", "podcast.mp3", map("bitrate", "192k", "sample_rate", 44100));
    let _ = media.encode_audio("master.wav", "stream.m4a", map("codec", "aac", "bitrate", "128k", "sample_rate", 48000));
    let _ = media.encode_audio("master.mp3", "archive.flac", map("quality", "lossless"));
    let _ = media.encode_audio("master.flac", "mono.wav", map("sample_rate", 16000, "channels", 1));

    // 2. Encode video to H.264 (720p @ 30fps) with one-call helper
    let r1 = media.encode_video("raw.mov", "web_720p.mp4", map(
        "codec", "h264",
        "resolution", "720p",
        "fps", 30.0,
        "quality", "high",
        "audio_codec", "aac",
        "audio_bitrate", "160k"
    ));
    if r1.is_ok() {
        println("H.264 encode: " + r1.unwrap().status);
    }

    // 3. Fluent H.265 (HEVC) 1080p pipeline with live progress
    let r2 = media.open("raw.mov")
        .video_codec("h265")
        .resolution("1080p")
        .fps(24.0)
        .quality("high")
        .audio_codec("aac")
        .audio_bitrate("192k")
        .sample_rate(48000)
        .channels(2)
        .on_progress(fn(p) {
            println("[encode] " + p.format());
        })
        .save("archive_hevc.mp4");
    if r2.is_ok() {
        println("H.265 encode: " + r2.unwrap().status);
    }
}
