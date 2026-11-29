// hello.mt — verify the toolchain and print media info.
// Run after `spkg install ffmpeg` inside a spid3r project.
import "ffmpeg/lib" as ff;

fn main() {
    let av = ff.check_available();
    if av.is_err() {
        println("ffmpeg not available: " + string(av.unwrap_err()));
        return 1;
    }
    let env_info = av.unwrap();
    println("ffmpeg:  " + string(env_info["ffmpeg"]));
    println("version: " + string(env_info["version"]));
    println("os:      " + string(env_info["os"]));
    return 0;
}
