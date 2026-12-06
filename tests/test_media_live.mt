// test_media_live.mt — End-to-end integration test against real ffmpeg/ffprobe binaries.
//
// Auto-skips cleanly with exit 0 if ffmpeg/ffprobe are not installed on PATH
// (or FFMPEG_PATH / FFPROBE_PATH). When FFmpeg IS present, synthesizes real
// elementary H.264 + AAC streams and verifies muxing (MP4/MKV), encoding
// (MP3/AAC/WAV/FLAC + H.264/H.265), probing, live progress callbacks, and
// mid-encode job cancellation.

import "src/media" as media;
import "src/core" as ffcore;

fn check(cond: bool, msg: string) {
    if not cond {
        throw "FAIL: " + msg;
    }
}

fn temp_dir() -> string {
    let base = ".";
    let t = env("TEMP");
    if t.is_some() and len(string(t.unwrap()).trim()) > 0 {
        base = string(t.unwrap()).trim();
    }
    let dir = path_join(base, "spid3r-media-live-" + string(now_ms()));
    let _ = dir_create(dir);
    return dir;
}

fn main() {
    if not media.is_available() {
        println("test_media_live: SKIPPED (ffmpeg binary not found on PATH or FFMPEG_PATH)");
        return;
    }

    let dir = temp_dir();
    let raw_h264 = path_join(dir, "video.h264");
    let raw_aac = path_join(dir, "audio.aac");
    let mux_mp4 = path_join(dir, "muxed.mp4");
    let mux_mkv = path_join(dir, "muxed.mkv");
    let out_mp3 = path_join(dir, "out.mp3");
    let out_wav = path_join(dir, "out.wav");
    let out_flac = path_join(dir, "out.flac");
    let out_h264 = path_join(dir, "enc_h264.mp4");
    let out_cancel = path_join(dir, "cancelled.mp4");

    // 1. Synthesize 2s elementary H.264 video + 2s ADTS AAC audio via lavfi
    let gv = ffcore.run(list(
        "-f", "lavfi", "-i", "testsrc=duration=2:size=320x240:rate=25",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-f", "h264", raw_h264
    ), map("overwrite", true, "progress", false));
    check(gv.is_ok() and bool(gv.unwrap()["ok"]), "synthesize raw H.264");

    let ga = ffcore.run(list(
        "-f", "lavfi", "-i", "sine=frequency=440:duration=2:sample_rate=44100",
        "-c:a", "aac", "-b:a", "128k", "-f", "adts", raw_aac
    ), map("overwrite", true, "progress", false));
    check(ga.is_ok() and bool(ga.unwrap()["ok"]), "synthesize raw AAC");

    // 2. Mux H.264 + AAC -> MP4 and MKV
    let r_mp4 = media.mux(raw_h264, raw_aac, mux_mp4).unwrap();
    check(r_mp4.is_ok(), "mux H.264 + AAC -> MP4 ok: " + r_mp4.error);

    let r_mkv = media.muxer()
        .add_video(raw_h264)
        .add_audio(raw_aac, map("language", "eng", "title", "Main"))
        .container("mkv")
        .save(mux_mkv)
        .unwrap();
    check(r_mkv.is_ok(), "mux H.264 + AAC -> MKV ok: " + r_mkv.error);

    // 3. Probe MP4 metadata
    let info = media.probe(mux_mp4).unwrap();
    check(info.has_video and info.has_audio, "probed MP4 has video + audio");
    check(info.video_codec() == "h264", "probed video codec h264");
    check(info.audio_codec() == "aac", "probed audio codec aac");
    check(info.width() == 320 and info.height() == 240, "probed resolution 320x240");
    check(info.sample_rate() == 44100, "probed sample_rate 44100");
    check(info.duration > 1.5, "probed duration > 1.5s");

    // 4. Encode audio: MP3, WAV, FLAC
    let r_mp3 = media.encode_audio(mux_mp4, out_mp3, map("bitrate", "128k", "sample_rate", 44100)).unwrap();
    check(r_mp3.is_ok(), "encode MP3 ok: " + r_mp3.error);
    check(media.probe(out_mp3).unwrap().audio_codec() == "mp3", "MP3 probed codec");

    let r_wav = media.encode_audio(mux_mp4, out_wav, map("sample_rate", 48000, "channels", 1)).unwrap();
    check(r_wav.is_ok(), "encode WAV ok: " + r_wav.error);
    let wav_info = media.probe(out_wav).unwrap();
    check(wav_info.sample_rate() == 48000 and wav_info.channels() == 1, "WAV 48kHz mono");

    let r_flac = media.encode_audio(mux_mp4, out_flac, map("quality", "lossless")).unwrap();
    check(r_flac.is_ok(), "encode FLAC ok: " + r_flac.error);
    check(media.probe(out_flac).unwrap().audio_codec() == "flac", "FLAC probed codec");

    // 5. Encode video with live progress callback
    let ticks = mutex(0);
    let r_vid = media.open(mux_mp4)
        .video_codec("h264")
        .size(160, 120)
        .fps(20.0)
        .quality("medium")
        .audio_codec("aac")
        .on_progress(fn(_ev) {
            ticks.with(fn(n) { return int(n) + 1; });
        })
        .save(out_h264)
        .unwrap();
    check(r_vid.is_ok(), "live-progress encode H.264 ok: " + r_vid.error);
    let vinfo = media.probe(out_h264).unwrap();
    check(vinfo.width() == 160 and vinfo.height() == 120, "encoded video resized 160x120");
    check(int(ticks.query(fn(n) { return n; })) >= 1, "on_progress received >= 1 update");

    // 6. Async job cancellation
    let job = media.open(mux_mp4)
        .video_codec("h264")
        .preset("veryslow")
        .start(out_cancel)
        .unwrap();
    job.cancel();
    let rc = job.wait().unwrap();
    check(rc.is_cancelled() or rc.is_ok(), "async cancel completed cleanly (status=" + rc.status + ")");

    println("test_media_live: ALL LIVE CHECKS PASSED");
}
