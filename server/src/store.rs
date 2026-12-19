//! 匿名用户和他们说的话。全部存在一个 SQLite 文件里。
//! 没有名字、手机号和好友关系；录音从不进来。

use crate::error::ApiError;
use axum::http::StatusCode;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{path::Path, sync::Mutex};

const DAY: i64 = 86_400_000;
/// 一次最多给一个人看多少句陌生人的话
const FEED: i64 = 30;
/// 页面限制每天 5 句，这里只防止有人绕过页面乱发
const MAX_PLANES_A_DAY: i64 = 30;

const SHAPES: [&str; 9] = [
    "round", "scallop", "flower", "burst", "sun", "hex", "shield", "cloud", "star",
];
const DECOS: [&str; 4] = ["plain", "dots", "ticks", "double"];
const FILLS: [&str; 8] = [
    "#ecc98f", "#dfae79", "#d9c3a0", "#c9a987", "#b08d6e", "#f0dfc0", "#cf9a68", "#e8cdb4",
];
const BANDS: [&str; 6] = [
    "#a5683f", "#8c7a5c", "#6f5a49", "#a98a6c", "#c08c4e", "#7d4f2e",
];

/// 奖章外观。对方的手机会照着画，所以每一项都只能是清单里的值。
#[derive(Serialize, Deserialize, Clone)]
pub struct Spec {
    pub shape: String,
    pub fill: String,
    pub band: String,
    pub deco: String,
    pub icon: String,
}

impl Spec {
    pub fn valid(&self, icon_exists: bool) -> bool {
        icon_exists
            && SHAPES.contains(&self.shape.as_str())
            && DECOS.contains(&self.deco.as_str())
            && FILLS.contains(&self.fill.as_str())
            && BANDS.contains(&self.band.as_str())
    }
}

pub struct Plane<'a> {
    pub key: &'a str,
    pub line: &'a str,
    pub raw: &'a str,
    pub tag: &'a str,
    pub name: Option<&'a str>,
    pub icon: Option<&'a str>,
}

pub struct Store(Mutex<Connection>);

fn fail(code: StatusCode, name: &'static str) -> ApiError {
    ApiError::new(code, name)
}
fn gone() -> ApiError {
    fail(StatusCode::NOT_FOUND, "gone")
}

impl From<rusqlite::Error> for ApiError {
    fn from(e: rusqlite::Error) -> Self {
        // 报错里只有 SQL 和约束名，没有用户内容
        tracing::error!("数据库出错：{e}");
        fail(StatusCode::INTERNAL_SERVER_ERROR, "db")
    }
}

fn random<const N: usize>() -> Result<[u8; N], ApiError> {
    let mut b = [0u8; N];
    getrandom::fill(&mut b).map_err(|_| fail(StatusCode::INTERNAL_SERVER_ERROR, "db"))?;
    Ok(b)
}

fn hash(token: &str) -> Vec<u8> {
    Sha256::digest(token.as_bytes()).to_vec()
}

impl Store {
    pub fn open(path: &str) -> Result<Self, Box<dyn std::error::Error>> {
        if let Some(dir) = Path::new(path).parent() {
            std::fs::create_dir_all(dir)?;
        }
        let db = Connection::open(path)?;
        db.pragma_update(None, "journal_mode", "WAL")?;
        db.pragma_update(None, "synchronous", "NORMAL")?;
        Ok(Self::setup(db)?)
    }

    fn setup(db: Connection) -> rusqlite::Result<Self> {
        db.pragma_update(None, "foreign_keys", true)?;
        // 删掉的内容直接抹掉，不留在文件的空闲页里
        db.pragma_update(None, "secure_delete", true)?;
        db.execute_batch(
            "CREATE TABLE IF NOT EXISTS users(
               id INTEGER PRIMARY KEY AUTOINCREMENT,
               token BLOB NOT NULL UNIQUE,
               seed INTEGER NOT NULL,
               created INTEGER NOT NULL);
             CREATE TABLE IF NOT EXISTS planes(
               id INTEGER PRIMARY KEY AUTOINCREMENT,
               user INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
               key TEXT NOT NULL,
               line TEXT NOT NULL,
               raw TEXT NOT NULL,
               tag TEXT NOT NULL,
               name TEXT,
               icon TEXT,
               created INTEGER NOT NULL,
               award TEXT,
               awarded INTEGER,
               opened INTEGER,
               UNIQUE(user, key));
             CREATE INDEX IF NOT EXISTS waiting ON planes(created) WHERE award IS NULL;",
        )?;
        Ok(Self(Mutex::new(db)))
    }

    #[cfg(test)]
    fn memory() -> Self {
        Self::setup(Connection::open_in_memory().unwrap()).unwrap()
    }

    /// 每次都是几条按主键的小查询，直接在当前线程做。
    fn db(&self) -> std::sync::MutexGuard<'_, Connection> {
        self.0.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn join(&self, seed: u32, now: i64) -> Result<String, ApiError> {
        let token: String = random::<32>()?.iter().map(|b| format!("{b:02x}")).collect();
        // 只存摘要，数据库泄露也不能冒充用户
        self.db().execute(
            "INSERT INTO users(token,seed,created) VALUES(?,?,?)",
            params![hash(&token), seed, now],
        )?;
        Ok(token)
    }

    pub fn who(&self, token: &str) -> Result<i64, ApiError> {
        self.db()
            .query_row("SELECT id FROM users WHERE token=?", [hash(token)], |r| {
                r.get(0)
            })
            .optional()?
            .ok_or_else(|| fail(StatusCode::UNAUTHORIZED, "who"))
    }

    /// 从头开始：账号和说过的话一起删掉。送给别人的奖章留在别人那里。
    pub fn leave(&self, me: i64) -> Result<(), ApiError> {
        self.db().execute("DELETE FROM users WHERE id=?", [me])?;
        Ok(())
    }

    /// `key` 由手机生成。断网重发时同一个 key 只会有一架。
    pub fn send(&self, me: i64, p: &Plane, now: i64) -> Result<i64, ApiError> {
        let db = self.db();
        let find = || {
            db.query_row(
                "SELECT id FROM planes WHERE user=? AND key=?",
                params![me, p.key],
                |r| r.get::<_, i64>(0),
            )
            .optional()
        };
        if let Some(id) = find()? {
            return Ok(id);
        }
        let n: i64 = db.query_row(
            "SELECT count(*) FROM planes WHERE user=? AND created>?",
            [me, now - DAY],
            |r| r.get(0),
        )?;
        if n >= MAX_PLANES_A_DAY {
            return Err(ApiError::busy());
        }
        db.execute(
            "INSERT INTO planes(user,key,line,raw,tag,name,icon,created) VALUES(?,?,?,?,?,?,?,?)",
            params![me, p.key, p.line, p.raw, p.tag, p.name, p.icon, now],
        )?;
        Ok(db.last_insert_rowid())
    }

    /// 第一位颁奖的人让飞机飞回去，后来的人得到 taken。不能给自己颁。
    pub fn award(
        &self,
        me: i64,
        plane: i64,
        name: &str,
        cite: &str,
        spec: &Spec,
        now: i64,
    ) -> Result<(), ApiError> {
        let db = self.db();
        let award = json!({"name":name,"cite":cite,"spec":spec}).to_string();
        let done = db.execute(
            "UPDATE planes SET award=?1,awarded=?2 WHERE id=?3 AND user<>?4 AND award IS NULL",
            params![award, now, plane, me],
        )?;
        if done == 1 {
            return Ok(());
        }
        let exists: bool = db.query_row(
            "SELECT EXISTS(SELECT 1 FROM planes WHERE id=? AND user<>?)",
            [plane, me],
            |r| r.get(0),
        )?;
        Err(if exists {
            fail(StatusCode::CONFLICT, "taken")
        } else {
            gone()
        })
    }

    /// 奖章已经存进主人的手机。之后不再下发。
    pub fn opened(&self, me: i64, plane: i64, now: i64) -> Result<(), ApiError> {
        self.db().execute(
            "UPDATE planes SET opened=? WHERE id=? AND user=? AND award IS NOT NULL AND opened IS NULL",
            [now, plane, me],
        )?;
        Ok(())
    }

    /// `feed` 是等人颁奖的陌生人的话，`planes` 是自己还没收下的。
    pub fn sync(&self, me: i64) -> Result<Value, ApiError> {
        let db = self.db();
        // 每个人看到的顺序不同，免得大家都抢着颁同一句；同一个人每次看到的顺序不变
        let feed = db
            .prepare_cached(
                "SELECT p.id,u.seed,p.line,p.raw,p.tag,p.name,p.icon
                 FROM planes p JOIN users u ON u.id=p.user
                 WHERE p.award IS NULL AND p.user<>?1
                 ORDER BY (p.id*7919+?1*104729)%10007,p.id LIMIT ?2",
            )?
            .query_map([me, FEED], |r| {
                Ok(json!({"id":r.get::<_,i64>(0)?,"seed":r.get::<_,u32>(1)?,
                          "line":r.get::<_,String>(2)?,"raw":r.get::<_,String>(3)?,
                          "tag":r.get::<_,String>(4)?,
                          "name":r.get::<_,Option<String>>(5)?,
                          "icon":r.get::<_,Option<String>>(6)?}))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        let planes = db
            .prepare_cached(
                "SELECT id,key,line,raw,tag,award,awarded FROM planes
                 WHERE user=? AND opened IS NULL ORDER BY awarded IS NULL,awarded,id",
            )?
            .query_map([me], |r| {
                let award = r
                    .get::<_, Option<String>>(5)?
                    .and_then(|s| serde_json::from_str::<Value>(&s).ok());
                Ok(json!({"id":r.get::<_,i64>(0)?,"key":r.get::<_,String>(1)?,
                          "line":r.get::<_,String>(2)?,"raw":r.get::<_,String>(3)?,
                          "tag":r.get::<_,String>(4)?,"award":award,
                          "at":r.get::<_,Option<i64>>(6)?}))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(json!({"feed":feed,"planes":planes}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: i64 = 1_800_000_000_000;
    fn spec() -> Spec {
        Spec {
            shape: "round".into(),
            fill: "#ecc98f".into(),
            band: "#a5683f".into(),
            deco: "dots".into(),
            icon: "star".into(),
        }
    }
    fn user(s: &Store) -> i64 {
        s.who(&s.join(3, NOW).unwrap()).unwrap()
    }
    fn plane(key: &str) -> Plane<'_> {
        Plane {
            key,
            line: "今天跑完了两公里",
            raw: "跑了两公里，中间走了一半。",
            tag: "运动",
            name: None,
            icon: None,
        }
    }
    fn code<T>(r: Result<T, ApiError>) -> &'static str {
        r.err().map_or("ok", |e| e.code)
    }
    fn len(v: &Value) -> usize {
        v.as_array().unwrap().len()
    }

    #[test]
    fn returns_only_after_a_stranger_awards() {
        let s = Store::memory();
        let (a, b) = (user(&s), user(&s));
        let id = s.send(a, &plane("k1"), NOW).unwrap();
        assert!(s.sync(a).unwrap()["planes"][0]["award"].is_null());
        // 自己的话不会出现在自己要颁的列表里，也不能给自己颁
        assert_eq!(s.sync(a).unwrap()["feed"], json!([]));
        assert_eq!(code(s.award(a, id, "x", "y", &spec(), NOW)), "gone");

        let seen = s.sync(b).unwrap()["feed"][0].clone();
        assert_eq!(seen["raw"], "跑了两公里，中间走了一半。");
        // 匿名：只有小猫样子和说的话，没有用户编号
        assert!(seen.get("user").is_none() && seen.get("key").is_none());

        s.award(b, id, "迈开一步奖", "真棒", &spec(), NOW).unwrap();
        assert_eq!(s.sync(a).unwrap()["planes"][0]["award"]["cite"], "真棒");
        assert_eq!(s.sync(b).unwrap()["feed"], json!([]));
        s.opened(a, id, NOW).unwrap();
        assert_eq!(s.sync(a).unwrap()["planes"], json!([]));
    }

    #[test]
    fn first_award_wins_and_resend_is_safe() {
        let s = Store::memory();
        let (a, b, c) = (user(&s), user(&s), user(&s));
        let id = s.send(a, &plane("k1"), NOW).unwrap();
        assert_eq!(s.send(a, &plane("k1"), NOW).unwrap(), id);
        s.award(b, id, "一", "y", &spec(), NOW).unwrap();
        assert_eq!(code(s.award(c, id, "二", "y", &spec(), NOW)), "taken");
        assert_eq!(s.sync(a).unwrap()["planes"][0]["award"]["name"], "一");
        // 还没颁奖的不能标成已打开，别人的也不能
        let id2 = s.send(a, &plane("k2"), NOW).unwrap();
        s.opened(a, id2, NOW).unwrap();
        s.opened(b, id, NOW).unwrap();
        assert_eq!(len(&s.sync(a).unwrap()["planes"]), 2);
    }

    #[test]
    fn leaving_erases_my_words_but_given_badges_stay() {
        let s = Store::memory();
        let (a, b) = (user(&s), user(&s));
        s.send(a, &plane("k1"), NOW).unwrap();
        let from_b = s.send(b, &plane("k1"), NOW).unwrap();
        s.award(a, from_b, "奖", "好", &spec(), NOW).unwrap();
        s.leave(a).unwrap();
        let left = s.sync(b).unwrap();
        assert_eq!(left["feed"], json!([]));
        assert_eq!(left["planes"][0]["award"]["name"], "奖");
        assert_eq!(code(s.who("不存在")), "who");
    }

    #[test]
    fn daily_cap_and_feed_limit() {
        let s = Store::memory();
        let (a, b) = (user(&s), user(&s));
        for i in 0..MAX_PLANES_A_DAY {
            s.send(a, &plane(&format!("k{i}")), NOW).unwrap();
        }
        assert_eq!(code(s.send(a, &plane("more"), NOW)), "busy");
        s.send(a, &plane("more"), NOW + DAY).unwrap();
        assert_eq!(len(&s.sync(b).unwrap()["feed"]), FEED as usize);
    }

    #[test]
    fn spec_is_whitelisted() {
        assert!(spec().valid(true) && !spec().valid(false));
        let mut bad = spec();
        bad.fill = "\"><script>".into();
        assert!(!bad.valid(true));
    }
}
