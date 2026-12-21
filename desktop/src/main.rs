#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]
mod audio;
mod llm;
mod store;
use anyhow::{Context, Result, bail, ensure};
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
    sync::atomic::{AtomicBool, Ordering::SeqCst},
};
use store::*;
static BUSY: AtomicBool = AtomicBool::new(false);
fn data() -> Result<PathBuf> {
    Ok(dirs::data_dir().context("找不到数据目录")?.join("TingJi2"))
}
fn recognize(file: &Path, count: i64) -> Result<Value> {
    let app = std::env::current_exe()?;
    let bin = app.parent().unwrap();
    let models = if cfg!(target_os = "macos") {
        bin.join("../Resources/Models")
    } else {
        bin.join("Models")
    };
    let mut cmd = Command::new(bin.join(if cfg!(windows) {
        "meeting-core.exe"
    } else {
        "meeting-core"
    }));
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }
    let out = cmd
        .current_dir(models)
        .arg(file)
        .arg(count.to_string())
        .output()
        .context("无法启动随包语音引擎，请检查安装目录")?;
    ensure!(
        out.status.success(),
        "语音引擎异常退出，请检查音频或尝试自动识别人数"
    );
    let result: Value = serde_json::from_slice(&out.stdout)?;
    if let Some(e) = result["error"].as_str() {
        bail!("{e}")
    }
    ensure!(
        result.as_array().is_some_and(|v| !v.is_empty()),
        "未识别到语音"
    );
    Ok(result)
}
fn transcribe(db: &Store, m: &mut Value, n: i64) -> Result<()> {
    ensure!(n == -1 || (1..=12).contains(&n), "人数无效");
    let dir = db.dir(id(m)?)?;
    let wav = dir.join("audio.wav");
    if !wav.is_file() {
        let original = dir.join("record.wav");
        db.normalized(m, &original)?;
        let _ = fs::remove_file(original);
    }
    let lines = recognize(&wav, n)?;
    m["lines"] = lines;
    m["count"] = json!(n);
    m["names"] = json!({});
    m["model"] = json!("");
    m["summary"] = json!("");
    m["error"] = json!("");
    db.save(m)
}
fn import(db: &Store, path: &Path) -> Result<Value> {
    let mut m = db.new_meeting(
        path.file_stem()
            .unwrap_or_default()
            .to_string_lossy()
            .as_ref(),
    )?;
    if let Err(e) = db.normalized(&mut m, path) {
        let dir = db.dir(id(&m)?)?;
        let _ = fs::remove_file(dir.join("converting.wav"));
        let _ = fs::remove_dir(dir);
        bail!("导入失败，请检查音频格式或磁盘空间。{e}")
    }
    Ok(m)
}
fn config_from(a: &Value, db: &Store) -> Result<Value> {
    let mut c = json!({"base":a["base"].as_str().unwrap_or("").trim(),"model":a["model"].as_str().unwrap_or("").trim(),"automatic":a["automatic"]==true});
    llm::endpoint(&c)?;
    let saved: bool = db.db.query_row(
        "select exists(select 1 from secrets where base=?1)",
        [c["base"].as_str().unwrap()],
        |r| r.get(0),
    )?;
    c["saved"] = json!(saved && a["clear"] != true);
    Ok(c)
}
fn dispatch(op: &str, a: &Value, db: &Store) -> Result<Value> {
    let sid = a["id"].as_str().unwrap_or("");
    let secret = a["key"].as_str().unwrap_or("");
    ensure!(
        !audio::active() || matches!(op, "meter" | "stop" | "pause" | "list"),
        "请先结束录音"
    );
    match op {
        "play" => {
            audio::play(
                db.dir(sid)?.join("audio.wav"),
                a["time"].as_f64().unwrap_or(0.),
            )?;
        }
        "init" => {
            if cfg!(target_os = "macos") {
                db.migrate(&db.root.with_file_name("TingJi"))?;
            }
            return db.config();
        }
        "list" => return db.list(),
        "settings" | "test" => {
            let mut c = config_from(a, db)?;
            if op == "test" {
                llm::request(&c, secret, None)?;
                return Ok(json!(true));
            }
            let base = c["base"].as_str().unwrap().to_owned();
            if a["clear"] == true {
                match llm::vault(&c)?.delete_credential() {
                    Ok(()) | Err(keyring::Error::NoEntry) => (),
                    Err(e) => return Err(e.into()),
                }
                db.db
                    .execute("delete from secrets where base=?1", [&base])?;
            } else if !secret.is_empty() {
                llm::vault(&c)?.set_password(secret)?;
                db.db
                    .execute("insert or ignore into secrets values (?1)", [&base])?;
                c["saved"] = json!(true);
            }
            db.settings(&c)?;
            return Ok(c);
        }
        "demo" => return import(db, &sample_file()?),
        "pick" => {
            let picker = rfd::FileDialog::new().set_title("选择会议音频").add_filter(
                "音频",
                &[
                    "wav", "m4a", "mp3", "flac", "ogg", "aac", "aiff", "caf", "mp4",
                ],
            );
            if let Some(path) = picker.pick_file() {
                return import(db, &path);
            }
        }
        "start" => {
            audio::silence();
            let m = db.new_meeting(a["title"].as_str().unwrap_or("会议录音"))?;
            let path = db.dir(id(&m)?)?.join("record.wav");
            if let Err(e) = audio::start(path.clone(), id(&m)?.to_string()) {
                let _ = fs::remove_file(&path);
                let _ = fs::remove_dir(path.parent().unwrap());
                bail!("无法启动麦克风，请检查系统权限和设备。{e}")
            }
            if let Err(e) = db.save(&m) {
                let _ = audio::stop(id(&m)?);
                return Err(e);
            }
            return Ok(m);
        }
        "meter" | "pause" => return audio::status(a["paused"].as_bool()),
        "stop" => audio::stop(sid)?,
        "remove" => {
            audio::silence();
            db.delete(sid)?;
        }
        "open" => {
            let _ = db.get(sid)?;
            open::that(db.dir(sid)?)?;
        }
        "rename" => {
            let mut m = db.get(sid)?;
            let name = a["name"].as_str().unwrap_or("").trim();
            ensure!(!name.is_empty(), "名称不能为空");
            if let Some(n) = a["speaker"].as_i64() {
                m["names"][n.to_string()] = json!(name);
                if m["summary"] != "" {
                    m["error"] = json!("姓名已修改，请重新总结。")
                }
            } else {
                m["title"] = json!(name)
            }
            db.save(&m)?
        }
        "asr" | "summary" => {
            let mut m = db.get(sid)?;
            let result = if op == "asr" {
                transcribe(db, &mut m, a["count"].as_i64().unwrap_or(-1))
            } else {
                let cfg = db.config()?;
                ensure!(
                    a["base"] == cfg["base"] && a["model"] == cfg["model"],
                    "总结设置已变化，请重新打开应用"
                );
                llm::request(&cfg, "", Some(transcript(&m)?)).and_then(|text| {
                    m["summary"] = json!(text);
                    m["model"] = cfg["model"].clone();
                    m["error"] = json!("");
                    db.save(&m)
                })
            };
            if let Err(e) = result {
                m["error"] = json!(format!("{e}"));
                db.save(&m)?;
                return Err(e);
            }
        }
        _ => bail!("未知操作"),
    }
    Ok(Value::Null)
}
#[tauri::command]
async fn call(op: String, args: Value) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || {
        if op == "position" {
            return Ok(json!(audio::position()));
        }
        if op == "silence" {
            audio::silence();
            return Ok(Value::Null);
        }
        if op == "meter" {
            return audio::status(None).map_err(|e| e.to_string());
        }
        let busy = !matches!(op.as_str(), "play" | "list");
        if busy && BUSY.swap(true, SeqCst) {
            return Err("正在处理上一项操作".into());
        }
        let result = data()
            .and_then(Store::open)
            .and_then(|db| dispatch(&op, &args, &db))
            .map_err(|e| format!("{e:#}"));
        if busy {
            BUSY.store(false, SeqCst)
        }
        result
    })
    .await
    .map_err(|e| e.to_string())?
}
fn main() {
    if std::env::args().nth(1).as_deref() == Some("--verify") {
        let result = verify();
        println!("{result:?}");
        std::process::exit(if result.is_ok() { 0 } else { 1 });
    }
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![call])
        .on_window_event(|_, ev| {
            if let tauri::WindowEvent::CloseRequested { api, .. } = ev
                && (audio::active() || BUSY.load(SeqCst))
            {
                api.prevent_close();
            }
        })
        .build(tauri::generate_context!())
        .expect("启动失败")
        .run(|_, event| {
            if let tauri::RunEvent::ExitRequested { api, .. } = event
                && (audio::active() || BUSY.load(SeqCst))
            {
                api.prevent_exit();
            }
        });
}
fn verify() -> Result<()> {
    let tmp = std::env::temp_dir().join(format!("tingji-{}", uuid::Uuid::new_v4()));
    let db = Store::open(tmp.clone())?;
    let sample = sample_file()?;
    let mut m = import(&db, &sample)?;
    transcribe(&db, &mut m, -1)?;
    let lines = m["lines"].as_array().unwrap();
    ensure!(
        lines.len() == 2
            && lines[0]["speaker"] != lines[1]["speaker"]
            && transcript(&m)?.contains("测试"),
        "分人验证失败"
    );
    let sid = id(&m)?.to_string();
    dispatch(
        "rename",
        &json!({"id":sid,"name":"示例","speaker":lines[0]["speaker"]}),
        &db,
    )?;
    drop(db);
    let db = Store::open(tmp.clone())?;
    ensure!(transcript(&db.get(&sid)?)?.contains("示例"), "重新加载失败");
    let mut c = defaults();
    if std::env::var("TINGJI_VERIFY_MAGPIE").as_deref() == Ok("1") {
        dispatch(
            "summary",
            &json!({"id":sid,"base":c["base"],"model":c["model"]}),
            &db,
        )?;
        ensure!(db.get(&sid)?["summary"] != "", "总结失败");
    } else {
        let listener = std::net::TcpListener::bind("127.0.0.1:0")?;
        c["base"] = json!(format!("http://{}/v1", listener.local_addr()?));
        db.settings(&c)?;
        let worker = std::thread::spawn(move || -> Result<()> {
            use std::io::{BufRead, Read, Write};
            let (mut socket, _) = listener.accept()?;
            socket.set_read_timeout(Some(std::time::Duration::from_secs(10)))?;
            let mut reader = std::io::BufReader::new(&socket);
            let mut size = 0usize;
            for line in reader.by_ref().lines() {
                let line = line?.to_lowercase();
                if line.is_empty() {
                    break;
                }
                if let Some(n) = line.strip_prefix("content-length: ") {
                    size = n.parse()?;
                }
            }
            ensure!(size < 100000);
            let mut buf = vec![0; size];
            reader.read_exact(&mut buf)?;
            let post: Value = serde_json::from_slice(&buf)?;
            ensure!(
                post["messages"][1]["content"]
                    .as_str()
                    .is_some_and(|s| s.contains("示例"))
            );
            let reply = json!({"choices":[{"message":{"content":"测试纪要"}}]}).to_string();
            write!(
                socket,
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                reply.len(),
                reply
            )?;
            Ok(())
        });
        dispatch(
            "summary",
            &json!({"id":sid,"base":c["base"],"model":c["model"]}),
            &db,
        )?;
        worker
            .join()
            .map_err(|_| anyhow::anyhow!("本地接口验证失败"))??;
        ensure!(db.get(&sid)?["summary"] == "测试纪要");
    }
    let before = db.get(&sid)?;
    c["base"] = json!("http://127.0.0.1:1/v1");
    db.settings(&c)?;
    ensure!(
        dispatch(
            "summary",
            &json!({"id":sid,"base":c["base"],"model":c["model"]}),
            &db
        )
        .is_err(),
        "服务异常处理失败"
    );
    ensure!(
        db.get(&sid)?["summary"] == before["summary"] && db.get(&sid)?["lines"] == before["lines"],
        "重试丢失数据"
    );
    drop(db);
    fs::remove_dir_all(tmp)?;
    Ok(())
}

fn sample_file() -> Result<PathBuf> {
    let app = std::env::current_exe()?;
    Ok(app.parent().unwrap().join(if cfg!(target_os = "macos") {
        "../Resources/双人会议示例.wav"
    } else {
        "双人会议示例.wav"
    }))
}
