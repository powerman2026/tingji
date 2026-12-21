use serde::Serialize;
use std::ffi::{CStr, CString, c_char, c_void};
use std::io::Read;

unsafe extern "C" {
    fn analyze(file: *const c_char, out: *mut c_void, speakers: i32) -> i32;
    fn load_asr() -> i32;
    fn decode(start: i32, end: i32) -> *mut c_char;
    fn release_text(p: *mut c_char);
    fn energy(i: i32) -> f32;
}
#[derive(Serialize)]
struct Line {
    start: f64,
    end: f64,
    speaker: i32,
    text: String,
}
type Turns = Vec<(i32, i32, i32)>;
// Called synchronously by analyze. The vector lives on the caller's stack.
#[unsafe(no_mangle)]
unsafe extern "C" fn add_turn(out: *mut c_void, a: f32, b: f32, id: i32) {
    unsafe { &mut *out.cast::<Turns>() }.push(((a * 16000.) as i32, (b * 16000.) as i32, id + 1))
}
fn transcribe(path: &str, speakers: i32) -> Result<Vec<Line>, String> {
    let file = CString::new(path).map_err(|_| "文件路径无效")?;
    let mut turns = Turns::new();
    let n = unsafe {
        analyze(
            file.as_ptr(),
            std::ptr::from_mut(&mut turns).cast(),
            speakers,
        )
    };
    if n == 0 {
        return Err("录音过短或无法读取".into());
    }
    if turns.is_empty() {
        return Err("没有检测到人声，请检查麦克风或音频文件".into());
    }
    if unsafe { load_asr() } == 0 {
        return Err("无法加载转写模型".into());
    }
    let mut lines = vec![];
    let mut until = 0;
    for (a, b, id) in turns {
        let mut i = a.max(until).max(0);
        let b = b.min(n);
        // Never decode simultaneous speech twice.
        if a < until - 3200
            && let Some(Line { speaker, .. }) = lines.last_mut()
        {
            *speaker = 0;
        }
        until = until.max(b);
        while i + 1600 < b {
            let end = if b - i > 320000 {
                (i + 192000..i + 318000)
                    .step_by(800)
                    .min_by(|&x, &y| unsafe { energy(x).total_cmp(&energy(y)) })
                    .unwrap()
                    + 800
            } else {
                b
            };
            let raw = unsafe { decode(i, end) };
            if raw.is_null() {
                return Err("语音识别失败".into());
            }
            let text = unsafe { CStr::from_ptr(raw) }
                .to_string_lossy()
                .trim()
                .to_owned();
            unsafe { release_text(raw) };
            if !text.is_empty() {
                lines.push(Line {
                    start: i as f64 / 16000.,
                    end: end as f64 / 16000.,
                    speaker: id,
                    text,
                })
            }
            i = end;
        }
    }
    if lines.is_empty() {
        return Err("没有识别到有效文字".into());
    }
    Ok(lines)
}
fn main() {
    let args: Vec<_> = std::env::args().collect();
    if args.get(1).is_some_and(|s| s == "chunks") {
        let mut text = String::new();
        std::io::stdin().read_to_string(&mut text).unwrap();
        let chunks = meeting_core::chunks(&text, 12000);
        println!("{}", serde_json::to_string(&chunks).unwrap());
        return;
    }
    match transcribe(
        &args[1],
        args.get(2).and_then(|s| s.parse().ok()).unwrap_or(-1),
    ) {
        Ok(lines) => println!("{}", serde_json::to_string(&lines).unwrap()),
        Err(s) => println!("{}", serde_json::json!({"error":s})),
    }
}
