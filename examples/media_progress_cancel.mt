// examples/04_progress_and_cancel.mt — Async MediaJob with live progress & cancellation.

import "src/media" as media;

fn main() {
    let started = media.open("long_input.mkv")
        .video_codec("h264")
        .resolution("1080p")
        .video_bitrate("4M")
        .audio_codec("aac")
        .audio_bitrate("192k")
        .on_progress(fn(ev) {
            println("Live: " + ev.format());
        })
        .start("encoded.mp4");

    if started.is_err() {
        println("Could not start job: " + string(started.unwrap_err()));
        return;
    }

    let job = started.unwrap();
    println("Job status: " + job.status());

    // Simulate user cancelling after 1.5 seconds
    sleep_ms(1500);
    if job.status() == "running" {
        println("Cancelling job...");
        job.cancel();
    }

    let res = job.wait();
    if res.is_ok() {
        let mr = res.unwrap();
        println("Final status: " + mr.status + " (elapsed " + string(mr.duration_ms) + " ms)");
        if mr.is_failed() {
            println("Error: " + mr.error);
        }
    }
}
