use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, params};
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};
use uuid::Uuid;

pub fn now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs_f64()
}
pub struct Store {
    pub root: PathBuf,
    pub db: Connection,
}
pub fn defaults() -> Value {
    json!({"base":"http://127.0.0.1:3425/v1","model":"devin/swe-2-1","automatic":false,"saved":false})
}
pub fn id(m: &Value) -> Result<&str> {
    m["id"].as_str().context("缺少记录 ID")
}
fn canonical(s: &str) -> Result<String> {
    Ok(Uuid::parse_str(s)?.to_string())
}
impl Store {
    pub fn open(root: PathBuf) -> Result<Self> {
        fs::create_dir_all(&root)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&root, fs::Permissions::from_mode(0o700))?;
        }
        let db = Connection::open(root.join("records.sqlite"))?;
        db.execute_batch("pragma secure_delete=ON;
 CREATE TABLE IF NOT EXISTS meetings(id text primary key, created real, data text);
 CREATE TABLE IF NOT EXISTS secrets(base text primary key); CREATE TABLE IF NOT EXISTS settings(id integer primary key, data text);
 CREATE TABLE IF NOT EXISTS migrated(id text primary key);")?;
        Ok(Self { db, root })
    }
    pub fn dir(&self, s: &str) -> Result<PathBuf> {
        Ok(self.root.join(canonical(s)?))
    }
    pub fn config(&self) -> Result<Value> {
        let s = self
            .db
            .query_row("select data from settings where id=1", [], |r| {
                r.get::<_, String>(0)
            })
            .optional()?;
        Ok(match s {
            Some(s) => serde_json::from_str(&s)?,
            None => defaults(),
        })
    }
    pub fn settings(&self, c: &Value) -> Result<()> {
        self.db.execute(
            "insert or replace into settings values (1,?1)",
            [c.to_string()],
        )?;
        Ok(())
    }
    pub fn list(&self) -> Result<Value> {
        let mut stmt = self
            .db
            .prepare("select data from meetings order by created desc")?;
        let rows = stmt.query_map([], |r| r.get::<_, String>(0))?;
        let mut out = vec![];
        for r in rows {
            let mut m: Value = serde_json::from_str(&r?)?;
            let file = self.dir(id(&m)?)?.join("audio.wav");
            if file.is_file() {
                m["file"] = json!(file);
            }
            out.push(m);
        }
        Ok(json!(out))
    }
    pub fn get(&self, s: &str) -> Result<Value> {
        let raw: String = self.db.query_row(
            "select data from meetings where id=?1",
            [canonical(s)?],
            |r| r.get(0),
        )?;
        Ok(serde_json::from_str(&raw)?)
    }
    pub fn save(&self, m: &Value) -> Result<()> {
        self.db.execute(
            "insert or replace into meetings values(?1,?2,?3)",
            params![
                canonical(id(m)?)?,
                m["date"].as_f64().context("日期无效")?,
                m.to_string()
            ],
        )?;
        Ok(())
    }
    pub fn new_meeting(&self, title: &str) -> Result<Value> {
        let m = json!({"id":Uuid::new_v4().to_string(),"date":now(),"title":title,"duration":0,"lines":[],"names":{},"summary":"","error":"处理未完成，可重新转写","count":-1,"model":""});
        fs::create_dir(self.dir(id(&m)?)?)?;
        Ok(m)
    }
    pub fn delete(&self, s: &str) -> Result<()> {
        let dir = self.dir(s)?;
        if dir.exists() {
            trash::delete(dir)?;
        }
        self.db
            .execute("delete from meetings where id=?1", [canonical(s)?])?;
        Ok(())
    }
    pub fn migrate(&self, old: &Path) -> Result<()> {
        if !old.is_dir() {
            return Ok(());
        }
        for entry in fs::read_dir(old)? {
            let e = entry?;
            if !e.file_type()?.is_dir() {
                continue;
            }
            let Ok(s) = canonical(&e.file_name().to_string_lossy()) else {
                continue;
            };
            if self
                .db
                .query_row(
                    "select 1 from migrated where id=?1 union select 1 from meetings where id=?1",
                    [&s],
                    |_| Ok(()),
                )
                .optional()?
                .is_some()
            {
                continue;
            }
            let Ok(raw) = fs::read(e.path().join("meeting.json")) else {
                continue;
            };
            let Ok(mut m) = serde_json::from_slice::<Value>(&raw) else {
                continue;
            };
            let audio = e.path().join("audio.wav");
            if !audio.is_file()
                || audio.is_symlink()
                || m["date"].as_f64().is_none()
                || !m["lines"].is_array()
            {
                continue;
            }
            m["id"] = json!(s);
            m["date"] = json!(m["date"].as_f64().unwrap() + 978307200.);
            if !m["names"].is_object() {
                m["names"] = json!({})
            }
            let d = self.dir(&s)?;
            fs::create_dir_all(&d)?;
            fs::copy(audio, d.join("audio.wav"))?;
            let txn = self.db.unchecked_transaction()?;
            self.save(&m)?;
            txn.execute("insert into migrated values(?1)", [s])?;
            txn.commit()?;
        }
        Ok(())
    }
    pub fn normalized(&self, m: &mut Value, source: &Path) -> Result<()> {
        let dir = self.dir(id(m)?)?;
        let tmp = dir.join("converting.wav");
        let duration = crate::audio::convert(source, &tmp)?;
        ensure!(duration > 0., "没有录音");
        fs::rename(tmp, dir.join("audio.wav"))?;
        m["duration"] = json!(duration);
        self.save(m)
    }
}
pub fn timestamp(s: f64) -> String {
    let n = s as u64;
    if n >= 3600 {
        format!("{:02}:{:02}:{:02}", n / 3600, n / 60 % 60, n % 60)
    } else {
        format!("{:02}:{:02}", n / 60, n % 60)
    }
}
pub fn transcript(m: &Value) -> Result<String> {
    let mut out = String::new();
    for l in m["lines"].as_array().context("逐字稿为空")? {
        let sp = l["speaker"].to_string();
        let label = m["names"][&sp]
            .as_str()
            .map(str::to_owned)
            .unwrap_or_else(|| {
                if sp == "0" {
                    "重叠发言".into()
                } else {
                    format!("发言人 {sp}")
                }
            });
        out += &format!(
            "[{}] {}：{}\n",
            timestamp(l["start"].as_f64().unwrap_or(0.)),
            label,
            l["text"].as_str().unwrap_or("")
        );
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn legacy_is_copied_once_and_keeps_renames() -> Result<()> {
        let root = std::env::temp_dir().join(Uuid::new_v4().to_string());
        let legacy = root.join("old");
        let uuid = Uuid::new_v4().to_string().to_uppercase();
        let src = legacy.join(&uuid);
        fs::create_dir_all(&src)?;
        fs::write(src.join("audio.wav"), b"fixture")?;
        let fixture = json!({"id":uuid,"title":"原始","date":1.0,"lines":[{"speaker":1,"start":71,"text":"测试"}],"names":{"1":"甲"}});
        fs::write(src.join("meeting.json"), fixture.to_string())?;
        let db = Store::open(root.join("new"))?;
        db.migrate(&legacy)?;
        let mut m = db.get(&uuid)?;
        assert_eq!(m["date"], 978307201.);
        assert_eq!(transcript(&m)?, "[01:11] 甲：测试\n");
        m["title"] = json!("改名");
        db.save(&m)?;
        db.migrate(&legacy)?;
        assert_eq!(db.get(&uuid)?["title"], "改名");
        assert_eq!(
            fs::read_to_string(src.join("meeting.json"))?,
            fixture.to_string()
        );
        assert!(db.dir("../old").is_err());
        drop(db);
        fs::remove_dir_all(root)?;
        Ok(())
    }
}
