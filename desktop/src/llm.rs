use anyhow::{Result, bail, ensure};
use reqwest::{Url, blocking::Client};
use serde_json::{Value, json};
use std::time::Duration;
#[path = "../../src/lib.rs"]
#[allow(dead_code)]
mod core;
pub fn endpoint(c: &Value) -> Result<Url> {
    let base = c["base"].as_str().unwrap_or("").trim_end_matches('/');
    let url = Url::parse(base)?;
    ensure!(
        url.host().is_some()
            && url.username().is_empty()
            && url.password().is_none()
            && url.query().is_none()
            && url.fragment().is_none(),
        "无效地址"
    );
    ensure!(
        url.scheme() == "https"
            || url.scheme() == "http"
                && matches!(url.host_str(), Some("127.0.0.1" | "localhost" | "[::1]")),
        "仅允许本机 HTTP 或 HTTPS"
    );
    ensure!(
        c["model"].as_str().is_some_and(|s| !s.trim().is_empty()),
        "请填写模型 ID"
    );
    Ok(if base.ends_with("/chat/completions") {
        url
    } else {
        Url::parse(&format!("{base}/chat/completions"))?
    })
}
pub fn vault(c: &Value) -> Result<keyring::Entry> {
    endpoint(c)?;
    Ok(keyring::Entry::new(
        "local.tingji.desktop",
        c["base"].as_str().unwrap(),
    )?)
}
pub fn request(c: &Value, secret: &str, transcript: Option<String>) -> Result<String> {
    let url = endpoint(c)?;
    let key = if secret.is_empty() && c["saved"] == true {
        vault(c)?.get_password()?
    } else {
        secret.to_string()
    };
    let builder = Client::builder();
    let builder = if matches!(url.host_str(), Some("127.0.0.1" | "localhost" | "[::1]")) {
        builder.no_proxy()
    } else {
        builder
    };
    let client = builder
        .timeout(Duration::from_secs(240))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    let send = |text: &str| -> Result<String> {
        let prompt = include_str!("prompt.txt");
        let msg = if text.is_empty() {
            json!([{"role":"user","content":"只回复连接成功"}])
        } else {
            json!([{"role":"system","content":prompt},{"role":"user","content":text}])
        };
        let mut req = client
            .post(url.clone())
            .json(&json!({"model":c["model"],"messages":msg,"stream":false}));
        if !key.is_empty() {
            req = req.bearer_auth(&key)
        }
        let res = req.send().map_err(|e| {
            if e.is_connect() {
                anyhow::anyhow!("无法连接总结服务，请检查服务是否启动及接口地址。")
            } else {
                e.into()
            }
        })?;
        if res.status().as_u16() == 429 {
            bail!("总结服务正在限流（429），请稍后重试或检查模型额度。录音和逐字稿不受影响。")
        }
        ensure!(
            res.status().is_success(),
            "总结服务返回 {}，请检查地址、模型和 API Key",
            res.status()
        );
        let data: Value = res.json()?;
        let choice = &data["choices"][0];
        let answer = choice["message"]["content"].as_str().unwrap_or("").trim();
        ensure!(
            !answer.is_empty() && choice["finish_reason"] != "length",
            "模型返回为空或被截断"
        );
        Ok(answer.to_string())
    };
    let Some(mut input) = transcript else {
        return send("");
    };
    ensure!(!input.is_empty(), "没有可总结的发言");
    for _ in 0..5 {
        let parts = core::chunks(&input, 12000);
        if parts.len() == 1 {
            return send(&input);
        }
        input = parts
            .iter()
            .map(|s| send(s))
            .collect::<Result<Vec<_>>>()?
            .join("\n");
    }
    bail!("会议内容过长")
}
#[test]
fn local_endpoint() {
    let mut c = json!({"base":"http://127.0.0.1:3425/v1/","model":"test"});
    assert_eq!(
        endpoint(&c).unwrap().as_str(),
        "http://127.0.0.1:3425/v1/chat/completions"
    );
    for base in [
        "http://example.org",
        "https://a:b@example.org",
        "file:///tmp/abc",
    ] {
        c["base"] = json!(base);
        assert!(endpoint(&c).is_err())
    }
}
