// test_media_unit.mt — Offline deterministic unit tests for the Spid3r `media` package.
//
// Exercises every layer without requiring ffmpeg/ffprobe on PATH:
//   - Codec / container / quality / resolution registries & error handling
//   - Muxer plan generation (H.264 + AAC -> MP4 with aac_adtstoasc & faststart,
//     multi-track MKV with audio languages & subtitles, selective transcode)
//   - Encoder plan generation (MP3, AAC, WAV, FLAC, H.264, H.265, resolution,
//     fps, sample_rate, channels, bitrate, quality, clip trim)
//   - Structured probing normalization (MediaInfo, VideoStream, AudioStream,
//     SubtitleStream) from synthetic ffprobe JSON
//   - Incremental progress parser & cooperative CancelToken pre-start cancellation

import "src/media" as media;
import "src/lib" as ff;
import "src/media_formats" as formats;
import "src/media_probe" as probem;
import "src/media_job" as jobm;
import "src/media_backend" as backend;

let passed: int = 0;

fn check(cond: bool, msg: string) {
    if not cond {
        throw "FAIL: " + msg;
    }
    passed += 1;
}

fn has_seq(xs: list, a: string, b: string) -> bool {
    let i = 0;
    while i + 1 < len(xs) {
        if string(xs[i]) == a and string(xs[i + 1]) == b {
            return true;
        }
        i += 1;
    }
    return false;
}

fn has_item(xs: list, v: string) -> bool {
    for x in xs {
        if string(x) == v {
            return true;
        }
    }
    return false;
}

fn test_registries() {
    check(len(media.supported_video_codecs()) >= 8, "video codecs listed");
    check(len(media.supported_audio_codecs()) >= 10, "audio codecs listed");
    check(len(media.supported_containers()) >= 12, "containers listed");

    check(formats.resolve_video_codec("h264").unwrap()["encoder"] == "libx264", "h264 -> libx264");
    check(formats.resolve_video_codec("h265").unwrap()["encoder"] == "libx265", "h265 -> libx265");
    check(formats.resolve_video_codec("HEVC").unwrap()["encoder"] == "libx265", "HEVC -> libx265");
    check(formats.resolve_video_codec("vp9").unwrap()["encoder"] == "libvpx-vp9", "vp9 -> libvpx-vp9");
    check(formats.resolve_video_codec("av1").unwrap()["encoder"] == "libaom-av1", "av1 -> libaom-av1");
    check(formats.resolve_video_codec("bogus").is_err(), "unknown video codec errs");

    check(formats.resolve_audio_codec("mp3").unwrap()["encoder"] == "libmp3lame", "mp3 -> libmp3lame");
    check(formats.resolve_audio_codec("aac").unwrap()["encoder"] == "aac", "aac -> aac");
    check(formats.resolve_audio_codec("wav").unwrap()["encoder"] == "pcm_s16le", "wav -> pcm_s16le");
    check(formats.resolve_audio_codec("flac").unwrap()["encoder"] == "flac", "flac -> flac");
    check(formats.resolve_audio_codec("opus").unwrap()["encoder"] == "libopus", "opus -> libopus");
    check(formats.resolve_audio_codec("nope").is_err(), "unknown audio codec errs");

    check(formats.resolve_container("mp4").unwrap()["muxer"] == "mp4", "mp4 container");
    check(formats.resolve_container(".MKV").unwrap()["muxer"] == "matroska", "mkv container");
    check(formats.container_for_path("song.flac").unwrap()["audio_only"] == true, "flac audio_only");
    check(formats.container_for_path("noext").is_err(), "path without extension errs");

    check(int(formats.quality_to_crf("high", "h264").unwrap()) == 20, "high h264 crf=20");
    check(int(formats.quality_to_crf("high", "h265").unwrap()) == 24, "high h265 crf=24");
    check(int(formats.quality_to_crf("lossless", "h264").unwrap()) == 0, "lossless crf=0");
    check(int(formats.quality_to_crf(100, "h264").unwrap()) == 14, "numeric quality 100");
    check(formats.quality_to_crf(150, "h264").is_err(), "quality > 100 errs");
    check(formats.quality_to_crf("invalid", "h264").is_err(), "unknown quality errs");

    let r1080 = formats.parse_resolution("1080p").unwrap();
    check(int(r1080["width"]) == 1920 and int(r1080["height"]) == 1080, "1080p resolution");
    let rcustom = formats.parse_resolution("1280x720").unwrap();
    check(int(rcustom["width"]) == 1280 and int(rcustom["height"]) == 720, "custom WxH resolution");
    check(formats.parse_resolution("badres").is_err(), "invalid resolution errs");
}

fn test_muxer_plans() {
    let mp4_plan = media.muxer()
        .add_video("video.h264")
        .add_audio("audio.aac")
        .container("mp4")
        .plan("output.mp4", false);
    check(mp4_plan.is_ok(), "mux H.264+AAC -> MP4 plan ok");
    let argv = mp4_plan.unwrap()["argv"];
    check(has_seq(argv, "-i", "video.h264"), "mux input 0 video.h264");
    check(has_seq(argv, "-i", "audio.aac"), "mux input 1 audio.aac");
    check(has_seq(argv, "-map", "0:v:0"), "mux map video stream");
    check(has_seq(argv, "-map", "1:a:0"), "mux map audio stream");
    check(has_seq(argv, "-c:v:0", "copy"), "mux stream-copy video");
    check(has_seq(argv, "-c:a:0", "copy"), "mux stream-copy audio");
    check(has_seq(argv, "-bsf:a:0", "aac_adtstoasc"), "mux auto-injects aac_adtstoasc for .aac -> mp4");
    check(has_seq(argv, "-movflags", "+faststart"), "mux enables faststart for mp4");
    check(has_seq(argv, "-f", "mp4"), "mux sets mp4 format");
    check(string(argv[len(argv) - 1]) == "output.mp4", "mux ends with output path");

    // 2. Multi-track MKV mux with 2 audio tracks + subtitle + language tags + shortest
    let mkv_plan = media.muxer()
        .add_video("clip.h264")
        .add_audio("en.aac", map("language", "eng", "title", "English"))
        .add_audio("es.opus", map("language", "spa", "title", "Spanish"))
        .add_subtitle("subs.srt", map("language", "eng"))
        .container("mkv")
        .shortest(true)
        .tag("title", "Demo Movie")
        .plan("movie.mkv", false);
    check(mkv_plan.is_ok(), "multi-track MKV plan ok");
    let m_argv = mkv_plan.unwrap()["argv"];
    check(has_seq(m_argv, "-map", "0:v:0"), "mkv video map");
    check(has_seq(m_argv, "-map", "1:a:0"), "mkv audio 0 map");
    check(has_seq(m_argv, "-map", "2:a:0"), "mkv audio 1 map");
    check(has_seq(m_argv, "-map", "3:s:0"), "mkv subtitle map");
    check(has_seq(m_argv, "-metadata:s:a:0", "language=eng"), "mkv audio 0 language tag");
    check(has_seq(m_argv, "-metadata:s:a:1", "title=Spanish"), "mkv audio 1 title tag");
    check(has_item(m_argv, "-shortest"), "mkv shortest flag");
    check(has_seq(m_argv, "-f", "matroska"), "mkv matroska muxer");
    check(not has_seq(m_argv, "-bsf:a:0", "aac_adtstoasc"), "mkv does not add mp4-only bsf");

    // 3. Validation errors
    check(media.muxer().plan("out.mp4", false).is_err(), "mux without tracks errs");
    check(media.muxer().add_video("v.h264").plan("", false).is_err(), "mux without output errs");
    check(media.mux("Z:/definitely/missing_v.h264", "Z:/definitely/missing_a.aac", "out.mp4").is_err(), "mux missing input errs");
}

fn test_encoder_plans() {
    // 1. Video encode: H.265 1080p @ 30fps, high quality, AAC 192k 48kHz stereo -> MP4
    let vplan = media.open("raw.mov")
        .video_codec("h265")
        .resolution("1080p")
        .fps(30.0)
        .quality("high")
        .audio_codec("aac")
        .audio_bitrate("192k")
        .sample_rate(48000)
        .channels(2)
        .plan("final.mp4", false);
    check(vplan.is_ok(), "H.265 video encode plan ok");
    let va = vplan.unwrap()["argv"];
    check(has_seq(va, "-c:v", "libx265"), "video codec libx265");
    check(has_seq(va, "-vf", "scale=1920:1080"), "resolution 1080p scale filter");
    check(has_seq(va, "-r", "30"), "fps 30");
    check(has_seq(va, "-crf", "24"), "h265 high quality crf 24");
    check(has_seq(va, "-pix_fmt", "yuv420p"), "default yuv420p for h265");
    check(has_seq(va, "-c:a", "aac"), "audio codec aac");
    check(has_seq(va, "-b:a", "192k"), "audio bitrate 192k");
    check(has_seq(va, "-ar", "48000"), "audio sample rate 48000");
    check(has_seq(va, "-ac", "2"), "audio channels 2");
    check(has_seq(va, "-movflags", "+faststart"), "mp4 faststart");

    // 2. Audio encodings: MP3, WAV, FLAC, AAC
    let mp3 = media.open("in.wav").no_video().audio_codec("mp3").audio_bitrate("256k").sample_rate(44100).plan("out.mp3", false);
    check(mp3.is_ok(), "MP3 plan ok");
    let mp3_a = mp3.unwrap()["argv"];
    check(has_item(mp3_a, "-vn"), "MP3 strips video");
    check(has_seq(mp3_a, "-c:a", "libmp3lame"), "MP3 uses libmp3lame");
    check(has_seq(mp3_a, "-b:a", "256k"), "MP3 bitrate 256k");
    check(has_seq(mp3_a, "-ar", "44100"), "MP3 sample rate 44100");

    let wav = media.open("in.mp3").plan("out.wav", false);
    check(wav.is_ok(), "WAV plan ok (inferred audio-only)");
    let wav_a = wav.unwrap()["argv"];
    check(has_item(wav_a, "-vn"), "WAV auto strips video");
    check(has_seq(wav_a, "-c:a", "pcm_s16le"), "WAV uses pcm_s16le");

    let flac = media.open("in.wav").quality("lossless").plan("out.flac", false);
    check(flac.is_ok(), "FLAC plan ok");
    let flac_a = flac.unwrap()["argv"];
    check(has_item(flac_a, "-vn"), "FLAC auto strips video");
    check(has_seq(flac_a, "-c:a", "flac"), "FLAC uses flac encoder");

    let h264_br = media.open("in.mkv").video_codec("h264").video_bitrate("4M").size(1280, 0).start_at("5").trim_duration("10").plan("clip.mp4", false);
    check(h264_br.is_ok(), "H.264 bitrate + aspect-preserving size + trim ok");
    let h_a = h264_br.unwrap()["argv"];
    check(has_seq(h_a, "-ss", "5"), "fast seek -ss 5");
    check(has_seq(h_a, "-t", "10"), "clip duration -t 10");
    check(has_seq(h_a, "-b:v", "4M"), "video bitrate 4M");
    check(has_seq(h_a, "-vf", "scale=1280:-2"), "aspect-preserving height -2");

    // Validation errors
    check(media.open("in.mp4").video_codec("invalid").plan("out.mp4", false).is_err(), "bad video codec errs");
    check(media.open("in.mp4").audio_codec("invalid").plan("out.mp4", false).is_err(), "bad audio codec errs");
    check(media.encode("Z:/missing_input.mp4", "out.mp4").is_err(), "missing input errs");
}

fn test_probe_normalization() {
    let raw = map(
        "format", map(
            "format_name", "mov,mp4,m4a,3gp,3g2,mj2",
            "duration", "125.5",
            "bit_rate", "2450000",
            "size", "38400000",
            "tags", map("title", "Sample Clip")
        ),
        "streams", list(
            map(
                "index", 0,
                "codec_type", "video",
                "codec_name", "h264",
                "profile", "High",
                "width", 1920,
                "height", 1080,
                "avg_frame_rate", "30000/1001",
                "bit_rate", "2250000",
                "pix_fmt", "yuv420p",
                "disposition", map("default", 1, "attached_pic", 0),
                "tags", map("language", "eng")
            ),
            map(
                "index", 1,
                "codec_type", "audio",
                "codec_name", "aac",
                "sample_rate", "48000",
                "channels", 2,
                "channel_layout", "stereo",
                "bit_rate", "192000",
                "disposition", map("default", 1),
                "tags", map("language", "eng", "title", "Main Stereo")
            ),
            map(
                "index", 2,
                "codec_type", "subtitle",
                "codec_name", "mov_text",
                "disposition", map("default", 0),
                "tags", map("language", "spa", "title", "Spanish")
            )
        ),
        "chapters", list()
    );

    let info = probem.from_ffprobe_data("sample.mp4", raw);
    check(info.path == "sample.mp4", "info.path");
    check(info.has_video and info.has_audio, "info has video + audio");
    check(info.width() == 1920 and info.height() == 1080, "info 1920x1080");
    check(info.video_codec() == "h264", "info video_codec h264");
    check(info.audio_codec() == "aac", "info audio_codec aac");
    check(info.sample_rate() == 48000, "info sample_rate 48000");
    check(info.channels() == 2, "info channels 2");
    check(info.fps() > 29.9 and info.fps() < 30.0, "info fps ~29.97");
    check(info.bitrate == 2450000, "info bitrate");
    check(len(info.subtitle_streams) == 1 and info.subtitle_streams[0].language == "spa", "info subtitle parsed");
    check(info.summary().contains("1920x1080") and info.summary().contains("48000Hz"), "info summary formatted");
    check(media.probe("").is_err(), "probe empty path errs");
    check(media.probe("Z:/definitely/missing_probe.mp4").is_err(), "probe missing file errs");
}

fn test_progress_and_cancellation() {
    let raw_prog = "frame=150\nfps=60.0\nbitrate=1800.5kbits/s\ntotal_size=1125000\nout_time_us=5000000\nspeed=2.0x\nprogress=continue\n";
    let ev = jobm.parse_progress_snapshot(raw_prog, 10.0);
    check(ev.percent == 50, "progress 50%");
    check(ev.time_sec == 5.0, "progress time 5s");
    check(ev.speed == 2.0, "progress speed 2x");
    check(ev.eta_sec == 2.5, "progress eta 2.5s");
    check(ev.frame == 150, "progress frame 150");
    check(ev.finished == false, "progress not finished");
    check(ev.format().contains("50%") and ev.format().contains("2.00x"), "progress format line");

    let end_prog = raw_prog + "out_time_us=10000000\nprogress=end\n";
    let ev_end = jobm.parse_progress_snapshot(end_prog, 10.0);
    check(ev_end.finished == true and ev_end.percent == 100, "progress end -> 100%");

    // Pre-cancelled token short-circuits cleanly before spawning FFmpeg
    let tok = media.cancel_token();
    check(not tok.is_cancelled(), "cancel token starts uncancelled");
    tok.cancel();
    check(tok.is_cancelled(), "cancel token transitions to cancelled");
    let plan = media.open("fake.mp4").plan("out.mp4", false).unwrap();
    let res = jobm.execute_plan(plan, map("cancel_token", tok));
    check(res.is_ok(), "pre-cancelled execute_plan returns ok(MediaResult)");
    let mr = res.unwrap();
    check(mr.is_cancelled() and mr.status == "cancelled" and not mr.ok, "MediaResult reports cancelled");

    // Error summary extraction
    let summary = backend.extract_error_summary("ffmpeg started on 2026\nCommand line: ffmpeg ...\n[error] Invalid data found when processing input\n");
    check(summary.contains("Invalid data found"), "error summary extracts diagnostic line");
}

fn main() {
    test_registries();
    test_muxer_plans();
    test_encoder_plans();
    test_probe_normalization();
    test_progress_and_cancellation();
    // Built-in FFmpeg power facade is available in the same package
    check(len(ff.preset_names()) > 0, "built-in ff.preset_names() available");
    let raw_cmd = ff.cmd().input("a.mp4").video_codec("libx264").output("b.mp4").build();
    check(has_seq(raw_cmd, "-i", "a.mp4") and has_seq(raw_cmd, "-c:v", "libx264"), "built-in ff.cmd() builder works");

    println("test_media_unit: " + string(passed) + " passed, 0 failed");
}
